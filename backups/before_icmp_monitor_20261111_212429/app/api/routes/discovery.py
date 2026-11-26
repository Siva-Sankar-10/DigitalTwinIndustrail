import ipaddress
import time


from dataclasses import asdict

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field
from sqlalchemy.orm import Session

from app.db.session import get_db
from app.models import Network, NetworkInterface
from app.services.device_identity import IdentityMatchDecision
from app.services.device_registry import register_device_observation

from app.services.network_discovery import (
    LocalNetworkCandidate,
    get_local_networks,
    get_hostname,
    ping_sweep,
    read_arp_table,
)


router = APIRouter(
    prefix="/api/v1/discovery",
    tags=["Automatic Network Discovery"],
)


class ScanRequest(BaseModel):
    interface_name: str = Field(min_length=1, max_length=100)


def _find_candidate(
    interface_name: str,
) -> LocalNetworkCandidate | None:

    return next(
        (
            item for item in get_local_networks()
            if item.interface_name == interface_name
        ),
        None,
    )


@router.get("/local-networks")
def list_local_networks():
    return [
        asdict(candidate)
        for candidate in get_local_networks()
    ]


@router.post("/scan")
async def scan_local_network(
    payload: ScanRequest,
    db: Session = Depends(get_db),
):
    candidate = _find_candidate(payload.interface_name)

    if candidate is None:
        raise HTTPException(
            status_code=404,
            detail="The selected network interface is no longer available.",
        )

    if not candidate.scan_eligible:
        raise HTTPException(
            status_code=422,
            detail=(
                f"Subnet {candidate.cidr} exceeds the "
                "512-address discovery limit."
            ),
        )

    subnet = ipaddress.ip_network(
        candidate.cidr,
        strict=True,
    )

    if not subnet.is_private or subnet.version != 4:
        raise HTTPException(
            status_code=403,
            detail="Only private IPv4 network discovery is permitted.",
        )

    started = time.monotonic()
    review_items = []
    discovered_items = []
    new_count = 0
    updated_count = 0

    try:
        network_record = (
            db.query(Network)
            .filter(Network.cidr == candidate.cidr)
            .first()
        )

        network_created = network_record is None

        if network_record is None:
            network_record = Network(
                name=f"Auto-discovered {candidate.interface_name}"[:120],
                cidr=candidate.cidr,
                gateway_ip=None,
                description=(
                    "Automatically detected from the monitoring "
                    "host's local network interface."
                ),
            )

            db.add(network_record)
            db.flush()

        local_interface = (
            db.query(NetworkInterface)
            .filter(
                NetworkInterface.network_id == network_record.id,
                NetworkInterface.name == candidate.interface_name,
            )
            .first()
        )

        if local_interface is None:
            local_interface = NetworkInterface(
                network_id=network_record.id,
                name=candidate.interface_name,
                ip_address=candidate.ip_address,
                mac_address=candidate.mac_address,
                interface_type="monitoring_host",
                is_enabled=True,
            )
            db.add(local_interface)
        else:
            local_interface.ip_address = candidate.ip_address
            local_interface.mac_address = candidate.mac_address
            local_interface.is_enabled = True

        # Register the monitoring computer itself.
        local_result = register_device_observation(
            db,
            network_id=network_record.id,
            source="local_interface",
            confidence=100,
            mac_address=candidate.mac_address,
            ip_address=candidate.ip_address,
            hostname=get_hostname(),
            device_type="monitoring_host",
            details="Observed from the monitoring host's active local interface.",
        )

        def record_result(result, ip, mac, source):
            nonlocal new_count, updated_count

            if result.decision == IdentityMatchDecision.REVIEW_REQUIRED:
                review_items.append({
                    "ip_address": ip,
                    "mac_address": mac,
                    "candidate_device_ids": list(
                        result.candidate_device_ids
                    ),
                    "message": result.message,
                })
                return

            if result.device is None:
                return

            if result.created:
                new_count += 1
            else:
                updated_count += 1

            discovered_items.append({
                "device_id": result.device.id,
                "hostname": result.device.hostname,
                "ip_address": ip,
                "mac_address": mac,
                "status": result.device.status,
                "source": source,
                "created": result.created,
            })

        record_result(
            local_result,
            candidate.ip_address,
            candidate.mac_address,
            "local_interface",
        )

        # Discover responding hosts on the authorized local subnet.
        responsive_ips = await ping_sweep(
            subnet,
            candidate.ip_address,
        )

        # Enrich responsive IPs with MAC evidence from the neighbor table.
        neighbors = await read_arp_table(subnet)

        for ip_address in responsive_ips:
            mac_address = neighbors.get(ip_address)

            source = "icmp_arp" if mac_address else "icmp"
            confidence = 95 if mac_address else 70

            result = register_device_observation(
                db,
                network_id=network_record.id,
                source=source,
                confidence=confidence,
                mac_address=mac_address,
                ip_address=ip_address,
                device_type="unknown",
                details=(
                    "ICMP echo response received during an "
                    "authorized local subnet scan. "
                    "MAC evidence collected from the ARP neighbor table "
                    "when available."
                ),
            )

            record_result(
                result,
                ip_address,
                mac_address,
                source,
            )

        db.commit()

        return {
            "status": "completed",
            "network_id": network_record.id,
            "network_created": network_created,
            "interface_name": candidate.interface_name,
            "local_ip": candidate.ip_address,
            "cidr": candidate.cidr,
            "targets_scanned": candidate.host_count - 1,
            "icmp_responses": len(responsive_ips),
            "new_devices": new_count,
            "updated_devices": updated_count,
            "review_required": len(review_items),
            "elapsed_seconds": round(
                time.monotonic() - started,
                2,
            ),
            "devices": discovered_items,
            "review_items": review_items,
            "limitations": [
                "ICMP-filtered devices may not respond.",
                "MAC addresses may be unavailable for remote or routed devices.",
                "This scan only covers the selected local IPv4 subnet.",
                "No AI classification is claimed by this discovery operation.",
            ],
        }

    except HTTPException:
        db.rollback()
        raise

    except Exception:
        db.rollback()
        raise



@router.post("/connection-check")
def check_monitoring_connection(
    db: Session = Depends(get_db),
):
    """
    Verify previously monitored interfaces.

    Monitoring disconnection does not determine individual device
    reachability. Existing device statuses are preserved.
    """

    current_interfaces = {
        item.interface_name.casefold(): item
        for item in get_local_networks()
    }

    tracked = (
        db.query(NetworkInterface, Network)
        .join(
            Network,
            Network.id == NetworkInterface.network_id,
        )
        .filter(
            NetworkInterface.interface_type == "monitoring_host"
        )
        .all()
    )

    if not tracked:
        return {
            "status": "not_configured",
            "monitoring_connected": None,
            "interfaces": [],
            "devices_marked_cached": 0,
        }

    network_states = {}
    interface_results = []

    for interface, network in tracked:
        candidate = current_interfaces.get(
            interface.name.casefold()
        )

        adapter_name = interface.name.casefold()

        is_wireless = adapter_name.startswith(
            ("wi-fi", "wifi", "wlan", "wireless")
        )

        connected = bool(
            candidate is not None
            and candidate.is_up
            and candidate.cidr == network.cidr
            and (
                not is_wireless
                or bool(candidate.ssid)
            )
        )

        network_states[network.id] = (
            network_states.get(network.id, False) or connected
        )

        if connected and candidate is not None:
            interface.ip_address = candidate.ip_address
            interface.mac_address = candidate.mac_address

        interface_results.append({
            "network_id": network.id,
            "network_name": network.name,
            "cidr": network.cidr,
            "interface_name": interface.name,
            "connected": connected,
            "ssid": candidate.ssid if candidate else None,
            "current_ip": candidate.ip_address if candidate else None,
        })

    db.commit()

    monitoring_connected = any(network_states.values())

    return {
        "status": (
            "connected"
            if monitoring_connected
            else "disconnected"
        ),
        "monitoring_connected": monitoring_connected,
        "interfaces": interface_results,
        "devices_marked_cached": 0,
    }
