from fastapi import APIRouter, Depends, HTTPException, Query
from sqlalchemy.orm import Session, selectinload

from app.db.session import get_db
from app.models import Device, Network, NetworkInterface


router = APIRouter(
    prefix="/api/v1/topology",
    tags=["Network Topology"],
)


def normalize_identifier(value):
    if value is None:
        return None
    return value.strip().lower() or None


@router.get("/{network_id}")
def get_network_topology(
    network_id: str,
    limit: int = Query(default=1000, ge=1, le=1000),
    db: Session = Depends(get_db),
):
    network = (
        db.query(Network)
        .options(selectinload(Network.interfaces))
        .filter(Network.id == network_id)
        .first()
    )

    if network is None:
        raise HTTPException(
            status_code=404,
            detail="Network not found",
        )

    total_devices = (
        db.query(Device)
        .filter(Device.network_id == network_id)
        .count()
    )

    devices = (
        db.query(Device)
        .options(selectinload(Device.interfaces))
        .filter(Device.network_id == network_id)
        .order_by(Device.updated_at.desc(), Device.id.asc())
        .limit(limit)
        .all()
    )

    nodes = [
        {
            "id": f"network:{network.id}",
            "label": network.name,
            "type": "network",
            "role": "network",
            "status": "available",
            "cidr": network.cidr,
            "ip_address": None,
            "mac_address": None,
        }
    ]

    edges = []

    network_node_id = f"network:{network.id}"

    if network.gateway_ip:
        gateway_node_id = f"gateway:{network.id}"

        nodes.append({
            "id": gateway_node_id,
            "label": "Gateway",
            "type": "gateway",
            "role": "gateway",
            "status": "unknown",
            "ip_address": network.gateway_ip,
            "mac_address": None,
        })

        edges.append({
            "source": network_node_id,
            "target": gateway_node_id,
            "relationship": "gateway_configuration",
            "evidence": "configured",
        })

    monitoring_interfaces = [
        item
        for item in network.interfaces
        if (item.interface_type or "").strip().lower()
        == "monitoring_host"
    ]

    monitoring_identifiers = set()

    for interface in monitoring_interfaces:
        ip = normalize_identifier(interface.ip_address)
        mac = normalize_identifier(interface.mac_address)

        if ip:
            monitoring_identifiers.add(("ip", ip))

        if mac:
            monitoring_identifiers.add(("mac", mac))

    matched_monitoring_interfaces = set()

    for device in devices:
        is_monitoring_host = False

        for interface in device.interfaces:
            ip = normalize_identifier(interface.ip_address)
            mac = normalize_identifier(interface.mac_address)

            if (
                ip and ("ip", ip) in monitoring_identifiers
            ) or (
                mac and ("mac", mac) in monitoring_identifiers
            ):
                is_monitoring_host = True
                break

        primary_interface = next(
            (
                item for item in device.interfaces
                if item.is_primary
            ),
            device.interfaces[0] if device.interfaces else None,
        )

        label = (
            device.hostname
            or device.vendor
            or f"{device.device_type.title()} {device.id[:8]}"
        )

        nodes.append({
            "id": f"device:{device.id}",
            "label": label,
            "type": device.device_type,
            "role": (
                "monitoring_host"
                if is_monitoring_host
                else "device"
            ),
            "status": device.status,
            "trust_state": device.trust_state,
            "ip_address": (
                primary_interface.ip_address
                if primary_interface else None
            ),
            "mac_address": (
                primary_interface.mac_address
                if primary_interface else None
            ),
            "vendor": device.vendor,
            "first_seen_at": (
                device.first_seen_at.isoformat()
                if device.first_seen_at else None
            ),
            "last_seen_at": (
                device.last_seen_at.isoformat()
                if device.last_seen_at else None
            ),
            "interfaces": [
                {
                    "ip_address": item.ip_address,
                    "mac_address": item.mac_address,
                    "interface_name": item.interface_name,
                    "is_primary": item.is_primary,
                }
                for item in device.interfaces
            ],
        })

        edges.append({
            "source": network_node_id,
            "target": f"device:{device.id}",
            "relationship": "logical_network_membership",
            "evidence": "inferred",
        })

        if is_monitoring_host:
            for index, monitoring_interface in enumerate(
                monitoring_interfaces
            ):
                interface_ip = normalize_identifier(
                    monitoring_interface.ip_address
                )
                interface_mac = normalize_identifier(
                    monitoring_interface.mac_address
                )

                device_matches = any(
                    (
                        interface_ip
                        and normalize_identifier(item.ip_address)
                        == interface_ip
                    )
                    or (
                        interface_mac
                        and normalize_identifier(item.mac_address)
                        == interface_mac
                    )
                    for item in device.interfaces
                )

                if device_matches:
                    matched_monitoring_interfaces.add(
                        monitoring_interface.id
                    )

    for interface in monitoring_interfaces:
        if interface.id in matched_monitoring_interfaces:
            continue

        node_id = f"monitoring-interface:{interface.id}"

        nodes.append({
            "id": node_id,
            "label": interface.name or "Monitoring Host",
            "type": "monitoring_host",
            "role": "monitoring_host",
            "status": (
                "active" if interface.is_enabled else "unknown"
            ),
            "ip_address": interface.ip_address,
            "mac_address": interface.mac_address,
        })

        edges.append({
            "source": network_node_id,
            "target": node_id,
            "relationship": "logical_network_membership",
            "evidence": "inferred",
        })

    return {
        "network_id": network.id,
        "network_name": network.name,
        "cidr": network.cidr,
        "gateway_ip": network.gateway_ip,
        "nodes": nodes,
        "edges": edges,
        "total_devices": total_devices,
        "returned_devices": len(devices),
        "limit": limit,
        "truncated": total_devices > len(devices),
    }