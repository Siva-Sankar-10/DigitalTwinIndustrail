import ipaddress

from fastapi import APIRouter, Depends, HTTPException, Query
from sqlalchemy.orm import Session, selectinload

from app.db.session import get_db
from app.models import Device, Network, NetworkInterface, ManagedNetworkDevice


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
            for monitoring_interface in monitoring_interfaces:
                interface_ip = normalize_identifier(monitoring_interface.ip_address)
                interface_mac = normalize_identifier(monitoring_interface.mac_address)
                device_matches = any(
                    (interface_ip and normalize_identifier(item.ip_address) == interface_ip)
                    or (interface_mac and normalize_identifier(item.mac_address) == interface_mac)
                    for item in device.interfaces
                )
                if device_matches:
                    matched_monitoring_interfaces.add(monitoring_interface.id)

    # Include registered Layer 3 devices and the neighbor evidence from their
    # most recent SNMPv3 read. LLDP neighbors are labeled by evidence source and
    # are not merged with host inventory without a verified address match.
    try:
        network_range = ipaddress.ip_network(network.cidr, strict=False) if network.cidr else None
    except ValueError:
        network_range = None
    for managed in db.query(ManagedNetworkDevice).order_by(ManagedNetworkDevice.name.asc()).all():
        snapshot = managed.latest_snapshot or {}
        if network_range:
            try:
                if ipaddress.ip_address(managed.address) not in network_range:
                    continue
            except ValueError:
                continue
        managed_id = f"managed:{managed.id}"
        interfaces = snapshot.get("interfaces", []) if isinstance(snapshot, dict) else []
        routes = snapshot.get("ipv4_routes", []) if isinstance(snapshot, dict) else []
        neighbors = snapshot.get("lldp_neighbors", []) if isinstance(snapshot, dict) else []
        nodes.append({
            "id": managed_id,
            "label": managed.name,
            "type": "managed_network_device",
            "role": "layer3_device",
            "status": managed.last_status,
            "ip_address": managed.address,
            "mac_address": None,
            "trust_state": "managed_profile",
            "vendor": (snapshot.get("system") or {}).get("sys_description") if isinstance(snapshot, dict) else None,
            "interface_count": len(interfaces),
            "route_count": len(routes),
            "interfaces": interfaces,
            "ipv4_routes": routes,
            "lldp_neighbors": neighbors,
            "last_polled_at": managed.last_polled_at.isoformat() if managed.last_polled_at else None,
            "collection_mode": snapshot.get("collection_mode", "snmpv3") if isinstance(snapshot, dict) else "snmpv3",
        })
        edges.append({"source": network_node_id, "target": managed_id, "relationship": "managed_l3_membership", "evidence": "registered_profile"})
        for index, neighbor in enumerate(neighbors if isinstance(neighbors, list) else []):
            if not isinstance(neighbor, dict):
                continue
            neighbor_name = neighbor.get("system_name") or neighbor.get("chassis_id")
            if not neighbor_name:
                continue
            neighbor_id = f"lldp:{managed.id}:{index}"
            nodes.append({
                "id": neighbor_id,
                "label": str(neighbor_name),
                "type": "lldp_neighbor",
                "role": "neighbor",
                "status": "observed",
                "ip_address": neighbor.get("management_address"),
                "mac_address": neighbor.get("chassis_id"),
                "local_port": neighbor.get("local_port_description") or neighbor.get("local_port_index"),
                "remote_port": neighbor.get("port_description") or neighbor.get("port_id"),
                "evidence_source": neighbor.get("evidence_source", "SNMPv3 LLDP"),
                "relationship_confidence": neighbor.get("relationship_confidence", "observed"),
            })
            edges.append({"source": managed_id, "target": neighbor_id, "relationship": "lldp_neighbor", "evidence": neighbor.get("evidence_source", "SNMPv3 LLDP")})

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

    topology_device_count = sum(1 for item in nodes if item.get("type") != "network")
    return {
        "network_id": network.id,
        "network_name": network.name,
        "cidr": network.cidr,
        "gateway_ip": network.gateway_ip,
        "nodes": nodes,
        "edges": edges,
        "total_devices": max(total_devices, topology_device_count),
        "returned_devices": topology_device_count,
        "limit": limit,
        "truncated": total_devices > len(devices),
    }
