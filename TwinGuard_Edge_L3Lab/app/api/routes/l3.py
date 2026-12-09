import ipaddress
import os
from datetime import datetime, timezone
from uuid import uuid4

from fastapi import APIRouter, Depends, HTTPException, status
from pydantic import BaseModel, ConfigDict, Field, ValidationError
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app.api.routes.auth import require_roles
from app.core.config import Settings
from app.db.session import get_db
from app.models.managed_network import ManagedDeviceSimulation, ManagedNetworkDevice
from app.models.accounts import AuditEvent
from app.schemas.managed_network import (
    ManagedNetworkDeviceCreate,
    ManagedNetworkDiscoveryRequest,
)
from app.services.snmpv3 import (
    SnmpV3Profile,
    poll_snmpv3_read_only,
    probe_snmpv3_system,
)


router = APIRouter(prefix="/api/v1/l3/devices", tags=["Layer 3 Lab Monitoring"])


class ManagedDeviceSimulationRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")
    scenario: str = Field(pattern="^(interface_failure|route_withdrawal)$")
    interface_index: str | None = Field(default=None, max_length=32)
    route_destination: str | None = Field(default=None, max_length=64)


def _allowed_networks() -> list[ipaddress.IPv4Network | ipaddress.IPv6Network]:
    configured = [
        value.strip()
        for value in Settings().management_cidrs.split(",")
        if value.strip()
    ]
    if not configured:
        raise HTTPException(
            status_code=503,
            detail="Set TWINGUARD_MANAGEMENT_CIDRS before adding or polling a device.",
        )
    try:
        networks = [ipaddress.ip_network(value, strict=False) for value in configured]
    except ValueError as exc:
        raise HTTPException(
            status_code=503,
            detail="TWINGUARD_MANAGEMENT_CIDRS contains an invalid network.",
        ) from exc
    if any(not network.is_private for network in networks):
        raise HTTPException(
            status_code=503,
            detail="Management allowlist entries must be private networks.",
        )
    return networks


def _validate_lab_address(address: str) -> None:
    parsed = ipaddress.ip_address(address)
    settings = Settings()
    if parsed.is_loopback:
        if settings.allow_loopback_snmp_mock:
            return
        raise HTTPException(
            status_code=403,
            detail="Loopback SNMP targets require TWINGUARD_ALLOW_LOOPBACK_SNMP_MOCK=true.",
        )
    if not parsed.is_private:
        raise HTTPException(status_code=403, detail="Only private lab targets are allowed.")
    if not any(parsed in network for network in _allowed_networks()):
        raise HTTPException(status_code=403, detail="Target is outside the configured lab allowlist.")


def _validate_lab_network(network: ipaddress.IPv4Network | ipaddress.IPv6Network) -> None:
    if not network.is_private:
        raise HTTPException(status_code=403, detail="Only private lab subnets are allowed.")
    if not any(
        network.version == allowed.version and network.subnet_of(allowed)
        for allowed in _allowed_networks()
    ):
        raise HTTPException(status_code=403, detail="Subnet is outside the configured lab allowlist.")


def _device_read(device: ManagedNetworkDevice) -> dict:
    return {
        "id": device.id,
        "name": device.name,
        "address": device.address,
        "port": device.port,
        "security_name": device.security_name,
        "auth_protocol": device.auth_protocol,
        "credential_configured": bool(
            os.getenv(device.auth_secret_env) and os.getenv(device.privacy_secret_env)
        ),
        "last_polled_at": device.last_polled_at.isoformat() if device.last_polled_at else None,
        "last_status": device.last_status,
        "last_error": device.last_error,
        "snapshot": device.latest_snapshot,
        "is_mock": bool(
            (device.latest_snapshot or {}).get("collection_mode") == "local_mock_fixture"
        ),
        "created_at": device.created_at.isoformat(),
    }


@router.post("/mock", status_code=status.HTTP_201_CREATED)
def add_local_mock_device(
    actor: dict = Depends(require_roles("network_admin", "admin")),
    db: Session = Depends(get_db),
):
    """Add a deterministic fixture without opening a network connection."""
    address = "127.0.0.1"
    if db.query(ManagedNetworkDevice).filter_by(address=address).first():
        raise HTTPException(status_code=409, detail="The local mock device already exists.")
    snapshot = {
        "system": {
            "sys_description": "TwinGuard isolated mock switch",
            "sys_name": "lab-switch-01",
            "sys_uptime_ticks": "864000",
        },
        "interfaces": [
            {"index": "1", "description": "uplink-to-router", "admin_status": "1", "operational_status": "1"},
            {"index": "2", "description": "lab-workstation", "admin_status": "1", "operational_status": "1"},
            {"index": "3", "description": "isolated-test-node", "admin_status": "1", "operational_status": "1"},
        ],
        "ipv4_routes": [
            {"destination": "192.168.50.0", "next_hop": "0.0.0.0", "mask": "255.255.255.0", "interface_index": "1"},
            {"destination": "10.20.0.0", "next_hop": "192.168.50.1", "mask": "255.255.0.0", "interface_index": "1"},
        ],
        "lldp_neighbors": [
            {
                "local_port_index": "1",
                "local_port_description": "uplink-to-router",
                "remote_index": "1",
                "chassis_id": "00:11:22:33:44:50",
                "port_id": "GigabitEthernet0/0",
                "port_description": "switch-uplink",
                "system_name": "lab-router-01",
                "system_description": "Local fixture router",
                "evidence_source": "LLDP-MIB mock fixture",
                "relationship_confidence": "simulated",
            },
            {
                "local_port_index": "2",
                "local_port_description": "lab-workstation",
                "remote_index": "1",
                "chassis_id": "00:11:22:33:44:60",
                "port_id": "Ethernet",
                "port_description": "workstation-nic",
                "system_name": "lab-workstation-01",
                "system_description": "Local fixture workstation",
                "evidence_source": "LLDP-MIB mock fixture",
                "relationship_confidence": "simulated",
            },
        ],
        "collection_mode": "local_mock_fixture",
    }
    device = ManagedNetworkDevice(
        id=str(uuid4()),
        name="Local mock switch",
        address=address,
        port=161,
        security_name="mock-user",
        auth_protocol="SHA256",
        auth_secret_env="TWINGUARD_SNMP_SECRET_MOCK_AUTH",
        privacy_secret_env="TWINGUARD_SNMP_SECRET_MOCK_PRIV",
        last_polled_at=datetime.now(timezone.utc),
        last_status="mock",
        latest_snapshot=snapshot,
    )
    db.add(device)
    db.add(AuditEvent(
        actor=actor.get("username", "unknown"),
        action="l3_mock_device_create",
        target=address,
        outcome="success",
        details={"device_id": device.id, "network_request_sent": False},
    ))
    db.commit()
    db.refresh(device)
    return _device_read(device)


@router.get("")
def list_managed_devices(
    _: dict = Depends(require_roles("network_admin", "admin")),
    db: Session = Depends(get_db),
):
    devices = db.query(ManagedNetworkDevice).order_by(ManagedNetworkDevice.name.asc()).all()
    return [_device_read(item) for item in devices]


@router.post("/discover")
async def discover_snmpv3_devices(
    payload: ManagedNetworkDiscoveryRequest,
    actor: dict = Depends(require_roles("network_admin", "admin")),
    db: Session = Depends(get_db),
):
    """Probe one explicitly selected, allowlisted subnet using SNMPv3 GET only."""
    network = ipaddress.ip_network(payload.cidr, strict=False)
    _validate_lab_network(network)
    auth_secret = os.getenv(payload.auth_secret_env)
    privacy_secret = os.getenv(payload.privacy_secret_env)
    if not auth_secret or not privacy_secret:
        raise HTTPException(
            status_code=503,
            detail="SNMPv3 credentials are not configured in the local environment.",
        )

    candidates = [str(address) for address in network.hosts()]
    if len(candidates) > 254:
        raise HTTPException(status_code=422, detail="Subnet discovery is capped at 254 host probes.")
    semaphore = asyncio.Semaphore(16)

    async def probe(address: str):
        async with semaphore:
            try:
                system = await probe_snmpv3_system(
                    SnmpV3Profile(
                        address=address,
                        port=payload.port,
                        security_name=payload.security_name,
                        auth_protocol=payload.auth_protocol,
                        auth_secret=auth_secret,
                        privacy_secret=privacy_secret,
                    )
                )
                return (address, system) if system else None
            except (RuntimeError, ValueError, TimeoutError):
                return None

    found = [result for result in await asyncio.gather(*(probe(ip) for ip in candidates)) if result]
    added = []
    existing = []
    for address, system in found:
        device = db.query(ManagedNetworkDevice).filter_by(address=address).first()
        if device:
            existing.append(address)
            continue
        device = ManagedNetworkDevice(
            id=str(uuid4()),
            name=(system.get("sys_name") or f"SNMP device {address}")[:120],
            address=address,
            port=payload.port,
            security_name=payload.security_name,
            auth_protocol=payload.auth_protocol,
            auth_secret_env=payload.auth_secret_env,
            privacy_secret_env=payload.privacy_secret_env,
            last_polled_at=datetime.now(timezone.utc),
            last_status="available",
            latest_snapshot={
                "system": system,
                "interfaces": [],
                "ipv4_routes": [],
                "lldp_neighbors": [],
                "collection_mode": "snmpv3_system_probe",
                "warnings": ["Run a full poll to collect interfaces, routes, and LLDP neighbors."],
            },
        )
        db.add(device)
        added.append({"address": address, "name": device.name})
    db.add(AuditEvent(
        actor=actor.get("username", "unknown"),
        action="l3_snmpv3_subnet_discovery",
        target=network.with_prefixlen,
        outcome="completed",
        details={
            "addresses_probed": len(candidates),
            "devices_found": len(found),
            "devices_added": len(added),
            "existing_devices": len(existing),
            "protocol": "snmpv3_auth_priv_get_only",
            "max_concurrency": 16,
        },
    ))
    db.commit()
    return {
        "cidr": network.with_prefixlen,
        "addresses_probed": len(candidates),
        "devices_found": len(found),
        "devices_added": added,
        "already_registered": existing,
        "configuration_writes_sent": False,
        "method": "snmpv3_auth_priv_get_only",
    }


@router.post("", status_code=status.HTTP_201_CREATED)
def add_managed_device(
    payload: ManagedNetworkDeviceCreate,
    actor: dict = Depends(require_roles("network_admin", "admin")),
    db: Session = Depends(get_db),
):
    _validate_lab_address(payload.address)
    device = ManagedNetworkDevice(
        id=str(uuid4()),
        name=payload.name.strip(),
        address=payload.address,
        port=payload.port,
        security_name=payload.security_name,
        auth_protocol=payload.auth_protocol,
        auth_secret_env=payload.auth_secret_env,
        privacy_secret_env=payload.privacy_secret_env,
    )
    db.add(device)
    db.add(AuditEvent(
        actor=actor.get("username", "unknown"),
        action="l3_device_profile_create",
        target=device.address,
        outcome="success",
        details={"device_id": device.id, "protocol": "snmpv3_auth_priv_read_only"},
    ))
    try:
        db.commit()
        db.refresh(device)
    except IntegrityError as exc:
        db.rollback()
        raise HTTPException(status_code=409, detail="A managed device already uses this address.") from exc
    return _device_read(device)


@router.post("/{device_id}/poll")
async def poll_managed_device(
    device_id: str,
    actor: dict = Depends(require_roles("network_admin", "admin")),
    db: Session = Depends(get_db),
):
    device = db.get(ManagedNetworkDevice, device_id)
    if device is None:
        raise HTTPException(status_code=404, detail="Managed device not found.")
    if (device.latest_snapshot or {}).get("collection_mode") == "local_mock_fixture":
        raise HTTPException(status_code=409, detail="Local mock fixtures do not perform network polling.")
    _validate_lab_address(device.address)
    auth_secret = os.getenv(device.auth_secret_env)
    privacy_secret = os.getenv(device.privacy_secret_env)
    if not auth_secret or not privacy_secret:
        raise HTTPException(
            status_code=503,
            detail="SNMPv3 credentials are not configured in the local environment.",
        )

    try:
        snapshot = await poll_snmpv3_read_only(
            SnmpV3Profile(
                address=device.address,
                port=device.port,
                security_name=device.security_name,
                auth_protocol=device.auth_protocol,
                auth_secret=auth_secret,
                privacy_secret=privacy_secret,
            )
        )
    except (RuntimeError, ValueError, ValidationError):
        db.rollback()
        device.last_status = "unreachable"
        device.last_error = "SNMPv3 polling failed; verify reachability and the read-only SNMPv3 profile."
        device.last_polled_at = datetime.now(timezone.utc)
        db.add(AuditEvent(
            actor=actor.get("username", "unknown"),
            action="l3_device_poll",
            target=device.address,
            outcome="failed",
            details={"device_id": device.id, "mode": "read_only"},
        ))
        db.commit()
        raise HTTPException(status_code=502, detail=device.last_error)
    except Exception:
        db.rollback()
        device.last_status = "error"
        device.last_error = "SNMPv3 polling failed due to an internal error."
        device.last_polled_at = datetime.now(timezone.utc)
        db.add(AuditEvent(
            actor=actor.get("username", "unknown"),
            action="l3_device_poll",
            target=device.address,
            outcome="failed",
            details={"device_id": device.id, "mode": "read_only"},
        ))
        db.commit()
        raise HTTPException(status_code=502, detail=device.last_error)

    device.latest_snapshot = snapshot
    device.last_polled_at = datetime.now(timezone.utc)
    device.last_status = "available"
    device.last_error = None
    db.add(AuditEvent(
        actor=actor.get("username", "unknown"),
        action="l3_device_poll",
        target=device.address,
        outcome="success",
        details={"device_id": device.id, "mode": "read_only"},
    ))
    db.commit()
    return _device_read(device)


@router.post("/{device_id}/simulate")
def simulate_managed_device_change(
    device_id: str,
    payload: ManagedDeviceSimulationRequest,
    actor: dict = Depends(require_roles("analyst", "network_admin", "admin")),
    db: Session = Depends(get_db),
):
    device = db.get(ManagedNetworkDevice, device_id)
    if device is None:
        raise HTTPException(status_code=404, detail="Managed device not found.")
    snapshot = device.latest_snapshot or {}
    interfaces = snapshot.get("interfaces", [])
    routes = snapshot.get("ipv4_routes", [])

    if payload.scenario == "interface_failure":
        if not payload.interface_index:
            raise HTTPException(status_code=422, detail="Select an observed interface index.")
        interface = next(
            (item for item in interfaces if str(item.get("index")) == payload.interface_index),
            None,
        )
        if interface is None:
            raise HTTPException(status_code=409, detail="That interface is not in the latest SNMP snapshot.")
        affected_routes = [
            route for route in routes
            if str(route.get("interface_index")) == payload.interface_index
        ]
        result = {
            "simulation_only": True,
            "real_device_modified": False,
            "snmp_set_sent": False,
            "scenario": payload.scenario,
            "device": {"id": device.id, "name": device.name, "address": device.address},
            "simulated_interface": {**interface, "operational_status": "down (simulated)"},
            "potentially_affected_routes": affected_routes,
            "confidence": "based_on_observed_route_interface_index",
            "note": "Dependent hosts and physical paths are not inferred without additional topology evidence.",
        }
        parameters = {"interface_index": payload.interface_index}
    else:
        if not payload.route_destination:
            raise HTTPException(status_code=422, detail="Select an observed IPv4 route destination.")
        route = next(
            (item for item in routes if str(item.get("destination")) == payload.route_destination),
            None,
        )
        if route is None:
            raise HTTPException(status_code=409, detail="That route is not in the latest SNMP snapshot.")
        result = {
            "simulation_only": True,
            "real_device_modified": False,
            "snmp_set_sent": False,
            "scenario": payload.scenario,
            "device": {"id": device.id, "name": device.name, "address": device.address},
            "simulated_withdrawn_route": route,
            "confidence": "route_observed_in_latest_snmp_snapshot",
            "note": "Impact on dependent networks is potential only; no route is changed on the device.",
        }
        parameters = {"route_destination": payload.route_destination}

    simulation = ManagedDeviceSimulation(
        device_id=device.id,
        scenario=payload.scenario,
        parameters=parameters,
        result=result,
        created_by=actor.get("username", "unknown"),
    )
    db.add(simulation)
    db.add(AuditEvent(
        actor=actor.get("username", "unknown"),
        action="l3_device_simulation",
        target=device.address,
        outcome="simulation_only",
        details={"device_id": device.id, "scenario": payload.scenario},
    ))
    db.commit()
    result["simulation_id"] = simulation.id
    result["created_at"] = simulation.created_at.isoformat()
    return result


@router.get("/{device_id}/simulations")
def list_managed_device_simulations(
    device_id: str,
    _: dict = Depends(require_roles("analyst", "network_admin", "admin")),
    db: Session = Depends(get_db),
):
    if db.get(ManagedNetworkDevice, device_id) is None:
        raise HTTPException(status_code=404, detail="Managed device not found.")
    records = (
        db.query(ManagedDeviceSimulation)
        .filter(ManagedDeviceSimulation.device_id == device_id)
        .order_by(ManagedDeviceSimulation.created_at.desc())
        .limit(100)
        .all()
    )
    return [
        {
            "id": item.id,
            "scenario": item.scenario,
            "parameters": item.parameters,
            "result": item.result,
            "created_by": item.created_by,
            "created_at": item.created_at.isoformat(),
        }
        for item in records
    ]
