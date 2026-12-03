from datetime import datetime, timezone
from typing import Literal

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, ConfigDict, Field
from sqlalchemy.orm import Session

from app.db.session import get_db
from app.api.routes.auth import require_roles
from app.models import Device, Network
from app.models.endpoint import EndpointAgent, EndpointSnapshot
from app.models.operations import SandboxSimulation

router = APIRouter(prefix="/api/v1/sandbox", tags=["Sandbox & Failure Simulation"])


SCENARIO_GUIDANCE = {
    "router_failure": {
        "title": "Router / gateway outage",
        "what_happens": "The selected gateway is modelled as unavailable. Devices may retain local link but lose routed access to other subnets and the internet.",
        "expected_symptoms": ["Default-gateway reachability fails", "Internet and inter-subnet traffic may stop", "DHCP renewals or DNS forwarding may fail if those services run on the gateway"],
        "operational_impact": "High when the target is the only default gateway. Redundant gateways, alternate routes and local-only services may continue working.",
        "recommended_checks": ["Verify gateway health and power", "Check WAN and LAN link state", "Check routing, VRRP/HSRP or other gateway redundancy", "Confirm DHCP and DNS service placement"],
        "recovery_guidance": "Restore the gateway or fail over to a verified standby router; then validate default routes and DNS resolution.",
    },
    "switch_uplink_failure": {
        "title": "Switch uplink failure",
        "what_happens": "The selected switch uplink is modelled as down. Devices behind that uplink may lose upstream connectivity while local switching on the same switch can remain available.",
        "expected_symptoms": ["Uplink link state down", "Downstream VLANs may lose upstream reachability", "Local same-switch traffic may continue"],
        "operational_impact": "Depends on which ports and VLANs are downstream of the failed uplink. TwinGuard cannot identify the exact downstream set without managed-switch port and topology telemetry.",
        "recommended_checks": ["Inspect switch uplink LEDs and interface counters", "Check trunk allowed VLANs and spanning-tree state", "Verify redundant uplinks and LACP status", "Review switch logs for link flaps"],
        "recovery_guidance": "Restore the physical link or fail over to a tested redundant uplink; verify trunk/VLAN and spanning-tree convergence.",
    },
    "host_failure": {
        "title": "Endpoint / server failure",
        "what_happens": "The selected endpoint is modelled as unavailable. Applications and services hosted only on that endpoint may become unreachable.",
        "expected_symptoms": ["Endpoint stops responding to network checks", "Hosted application or file services may become unavailable", "Clients may report connection timeouts"],
        "operational_impact": "Limited to the selected host and its dependent services. Dependencies are not inferred unless separately documented.",
        "recommended_checks": ["Check host power and operating-system health", "Review endpoint agent last-seen time", "Check application and service health", "Verify backups and high-availability replicas"],
        "recovery_guidance": "Restore the host or fail over the affected workload to a verified replica, then confirm service and data integrity.",
    },
    "dns_failure": {
        "title": "DNS resolver failure",
        "what_happens": "Name resolution is modelled as unavailable. Existing connections and cached DNS records may continue temporarily, but new name lookups can fail.",
        "expected_symptoms": ["Domain names fail to resolve", "Applications may report host-not-found errors", "Cached names may work until their TTL expires"],
        "operational_impact": "Potentially broad for services addressed by hostname. Direct-IP connectivity may remain available. Devices listed are potential consumers, not confirmed DNS dependants.",
        "recommended_checks": ["Check resolver availability and port 53", "Validate client DNS settings", "Inspect forwarders and authoritative zones", "Test resolution from affected VLANs"],
        "recovery_guidance": "Restore the resolver or switch clients to an approved redundant resolver; validate internal and external records.",
    },
    "virtual_port_failure": {
        "title": "Listening service port failure",
        "what_happens": "The selected observed listening/bound socket is modelled as unavailable. The application bound to that port may no longer accept new connections.",
        "expected_symptoms": ["TCP connection attempts may be refused or time out", "The service health check may fail", "Existing sessions may behave differently depending on the application"],
        "operational_impact": "Limited to clients and services that depend on the selected host and port. The process is not stopped and the real socket remains open.",
        "recommended_checks": ["Confirm the service is expected to listen on this port", "Review host firewall rules", "Check service logs and health checks", "Verify load-balancer or failover targets"],
        "recovery_guidance": "Restore the service listener or route clients to a healthy redundant instance; verify the expected port and service response.",
    },
}


class SimulationRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")
    network_id: str = Field(min_length=36, max_length=36)
    scenario: Literal["router_failure", "switch_uplink_failure", "host_failure", "dns_failure", "virtual_port_failure"]
    target_device_id: str | None = Field(default=None, max_length=36)
    port_number: int | None = Field(default=None, ge=1, le=65535)


def _device_summary(device: Device, classification: str):
    primary = next((item for item in device.interfaces if item.is_primary), device.interfaces[0] if device.interfaces else None)
    return {
        "device_id": device.id,
        "hostname": device.hostname,
        "device_type": device.device_type,
        "ip_address": primary.ip_address if primary else None,
        "mac_address": primary.mac_address if primary else None,
        "last_seen_at": device.last_seen_at.isoformat() if device.last_seen_at else None,
        "impact_classification": classification,
    }


@router.post("/simulations")
def run_failure_simulation(
    payload: SimulationRequest,
    _: dict = Depends(require_roles("analyst", "network_admin", "admin")),
    db: Session = Depends(get_db),
):
    network = db.get(Network, payload.network_id)
    if network is None:
        raise HTTPException(status_code=404, detail="Network not found")

    devices = db.query(Device).filter(Device.network_id == network.id).all()
    target = None
    if payload.target_device_id:
        target = db.get(Device, payload.target_device_id)
        if target is None or target.network_id != network.id:
            raise HTTPException(status_code=404, detail="Target device is not part of the selected network")

    result_port = None
    if payload.scenario == "router_failure":
        if target is None or target.device_type.lower() not in {"router", "gateway"}:
            raise HTTPException(status_code=422, detail="Select a discovered router or gateway as the failure target")
        impact = [_device_summary(item, "potentially_affected") for item in devices if item.id != target.id]
        note = "Network-wide impact is estimated from shared network membership. Physical routing dependencies are not confirmed."
    elif payload.scenario == "switch_uplink_failure":
        if target is None or target.device_type.lower() != "switch":
            raise HTTPException(status_code=422, detail="Select a discovered switch as the failure target")
        impact = [_device_summary(item, "potentially_affected") for item in devices if item.id != target.id]
        note = "Downstream devices are potential impacts only. Exact switch-port dependencies require managed-switch telemetry and a confirmed port map."
    elif payload.scenario == "host_failure":
        if target is None:
            raise HTTPException(status_code=422, detail="Select a device for host failure simulation")
        impact = [_device_summary(target, "simulated_target")]
        note = "Only the selected host is directly simulated. Dependent services are not inferred without dependency telemetry."
    elif payload.scenario == "dns_failure":
        impact = [_device_summary(item, "potentially_affected") for item in devices]
        note = "DNS dependency is not measured per device; listed devices are potential impacts, not confirmed failures."
    else:
        if target is None or payload.port_number is None:
            raise HTTPException(status_code=422, detail="Select a device and TCP/UDP port number")
        matching_agent = db.query(EndpointAgent).filter(EndpointAgent.hostname.ilike(target.hostname or "")).first() if target.hostname else None
        snapshot = db.query(EndpointSnapshot).filter(EndpointSnapshot.agent_id == matching_agent.id).first() if matching_agent else None
        port_records = (snapshot.payload or {}).get("listening_ports", []) if snapshot and isinstance(snapshot.payload, dict) else []
        observed_port = next((item for item in port_records if isinstance(item, dict) and (item.get("local_address") or {}).get("port") == payload.port_number), None)
        if observed_port is None:
            raise HTTPException(status_code=409, detail="The selected port was not found in the target endpoint's latest agent snapshot. Refresh endpoint telemetry before simulating this port.")
        impact = [_device_summary(target, "simulated_target")]
        note = "This models the observed listening port becoming unavailable. No real socket is closed and no service is stopped."
        result_port = {
            "port": payload.port_number,
            "protocol": observed_port.get("protocol"),
            "pid": observed_port.get("pid"),
            "process_name": observed_port.get("process_name"),
            "observed_state": observed_port.get("state"),
        }

    result = {
        "simulation_only": True,
        "real_network_modified": False,
        "packets_sent": False,
        "services_stopped": False,
        "scenario": payload.scenario,
        "network": {"id": network.id, "name": network.name, "cidr": network.cidr},
        "target_device": _device_summary(target, "simulated_failure_target") if target else None,
        "simulated_virtual_port": result_port if payload.scenario == "virtual_port_failure" else None,
        "potentially_affected_devices": impact,
        "potential_impact_count": len(impact),
        "confidence": "limited_without_port_and_dependency_telemetry",
        "limitations": note,
        "scenario_details": SCENARIO_GUIDANCE[payload.scenario],
        "assumptions": [
            "This is a model based on the saved inventory, not a live fault injection.",
            "Potentially affected devices are not confirmed dependants unless explicit topology evidence is available.",
            "No network interface is disabled, no service is stopped, and no packet is generated by this simulation.",
        ],
        "created_at": datetime.now(timezone.utc).isoformat(),
    }
    record = SandboxSimulation(
        network_id=network.id,
        scenario=payload.scenario,
        target_device_id=payload.target_device_id,
        parameters={"port_number": payload.port_number},
        result=result,
        execution_mode="simulation_only",
    )
    db.add(record)
    db.commit()
    result["simulation_id"] = record.id
    return result


@router.get("/simulations")
def list_simulations(network_id: str | None = None, db: Session = Depends(get_db)):
    query = db.query(SandboxSimulation)
    if network_id:
        query = query.filter(SandboxSimulation.network_id == network_id)
    records = query.order_by(SandboxSimulation.created_at.desc()).limit(100).all()
    return [{
        "id": item.id,
        "network_id": item.network_id,
        "scenario": item.scenario,
        "target_device_id": item.target_device_id,
        "created_at": item.created_at.isoformat(),
        "execution_mode": item.execution_mode,
        "result": item.result,
    } for item in records]
