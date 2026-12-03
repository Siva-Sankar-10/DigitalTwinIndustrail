from datetime import datetime, timezone
from pathlib import Path

from fastapi import APIRouter, Depends
from sqlalchemy.orm import Session, joinedload

from app.db.session import get_db
from app.models.device import Device
from app.models.endpoint import EndpointAgent, EndpointSnapshot
from app.models.accounts import AuditEvent
from app.api.routes.auth import require_roles
from app.services.security_detection import detect_snapshot_findings
from app.services.security_lab_checks import run_local_security_checks

router = APIRouter(prefix="/api/v1/security", tags=["Security Intelligence"])


@router.post("/lab-checks/run")
def run_lab_checks(
    actor: dict = Depends(require_roles("analyst", "network_admin", "admin")),
    db: Session = Depends(get_db),
):
    """Review local source/configuration without sending probes to a network."""
    project_root = Path(__file__).resolve().parents[3]
    report = run_local_security_checks(project_root)
    db.add(AuditEvent(
        actor=actor.get("username", "unknown"),
        action="local_security_lab_check",
        outcome="completed",
        details={"scope": report["scope"], "summary": report["summary"]},
    ))
    db.commit()
    return report


@router.get("/findings")
def list_security_findings(db: Session = Depends(get_db)):
    """Return only evidence-backed findings from latest enrolled endpoint snapshots.

    Network-only devices without an endpoint agent cannot provide process IDs,
    so they are never assigned fabricated process evidence.
    """
    agents = (
        db.query(EndpointAgent)
        .filter(EndpointAgent.status == "active")
        .all()
    )
    snapshots = {
        item.agent_id: item
        for item in db.query(EndpointSnapshot).all()
    }
    devices = db.query(Device).options(
        joinedload(Device.interfaces), joinedload(Device.network)
    ).all()
    devices_by_hostname = {
        item.hostname.strip().casefold(): item
        for item in devices
        if item.hostname and item.hostname.strip()
    }

    findings = []
    for agent in agents:
        snapshot = snapshots.get(agent.id)
        if snapshot is None:
            continue
        device = devices_by_hostname.get((agent.hostname or "").strip().casefold())
        if device is None or device.network_id is None or not device.interfaces:
            continue
        findings.extend(
            detect_snapshot_findings(
                agent=agent,
                snapshot=snapshot,
                device=device,
            )
        )

    findings.sort(key=lambda item: item["observed_at"], reverse=True)
    return {
        "status": "findings" if findings else "clear",
        "count": len(findings),
        "findings": findings,
        "message": (
            "Evidence-backed suspicious behavior detected. Investigation is required."
            if findings
            else "No threats detected by the currently enabled detection rules."
        ),
        "coverage_note": (
            "Process-level findings are available only for discovered devices with an enrolled endpoint agent. "
            "A clear result does not prove that every network device is malware-free."
        ),
    }


@router.get("/risk-assessments")
def list_risk_assessments(db: Session = Depends(get_db)):
    """Return transparent device risk triage, not a trained breach probability.

    The current project stores only the latest endpoint snapshot and has no
    labelled leak/no-leak training corpus. Therefore this is an explainable
    rules-based baseline. A Random Forest must not be presented as trained until
    real, reviewed labels and time-separated validation data exist.
    """
    agents = db.query(EndpointAgent).filter(EndpointAgent.status == "active").all()
    snapshots = {
        item.agent_id: item
        for item in db.query(EndpointSnapshot).all()
    }
    agents_by_host = {
        (agent.hostname or "").strip().casefold(): agent
        for agent in agents
        if (agent.hostname or "").strip()
    }

    findings_by_host: dict[str, list[dict]] = {}
    devices = db.query(Device).options(
        joinedload(Device.interfaces), joinedload(Device.network)
    ).all()
    for agent in agents:
        snapshot = snapshots.get(agent.id)
        if snapshot is None:
            continue
        device = next((d for d in devices if d.hostname and d.hostname.strip().casefold() == agent.hostname.strip().casefold()), None)
        if device is not None:
            findings_by_host.setdefault(device.hostname.strip().casefold(), []).extend(
                detect_snapshot_findings(agent=agent, snapshot=snapshot, device=device)
            )

    assessments = []
    for device in devices:
        factors: list[dict[str, str | int]] = []
        score = 0
        trust = (device.trust_state or "unknown").casefold()
        identity = (device.identity_state or "unknown").casefold()
        if trust in {"untrusted", "unknown"}:
            score += 20
            factors.append({"code": "trust_not_established", "points": 20, "description": "Device trust has not been established."})
        if identity == "new":
            score += 10
            factors.append({"code": "new_device_identity", "points": 10, "description": "Device identity is new and should be reviewed."})

        agent = agents_by_host.get((device.hostname or "").strip().casefold())
        snapshot = snapshots.get(agent.id) if agent else None
        payload = snapshot.payload if snapshot and isinstance(snapshot.payload, dict) else {}
        ports = payload.get("listening_ports") or []
        wildcard_ports = []
        for port in ports:
            if not isinstance(port, dict):
                continue
            address = port.get("local_address") or {}
            bind_ip = str(address.get("ip") or "")
            if bind_ip in {"0.0.0.0", "::", "::0"}:
                wildcard_ports.append(port)
        if wildcard_ports:
            points = min(20, 5 + len(wildcard_ports) * 3)
            score += points
            factors.append({"code": "wildcard_listener", "points": points, "description": f"{len(wildcard_ports)} listening socket(s) bind to all local addresses; verify firewall policy and service necessity."})

        device_findings = findings_by_host.get((device.hostname or "").strip().casefold(), [])
        if device_findings:
            points = min(50, 25 * len(device_findings))
            score += points
            factors.append({"code": "evidence_backed_detection", "points": points, "description": f"{len(device_findings)} evidence-backed security detection(s) require investigation."})

        score = min(100, score)
        level = "critical" if score >= 80 else "high" if score >= 60 else "medium" if score >= 30 else "low"
        ip_addresses = sorted({item.ip_address for item in device.interfaces if item.ip_address})
        if snapshot is None:
            coverage = "network_inventory_only"
            coverage_note = "No enrolled endpoint snapshot is available; process and listening-port evidence is unavailable."
        else:
            coverage = "endpoint_snapshot_available"
            coverage_note = "Assessment uses the latest endpoint snapshot only; no historical trend model is available yet."
        assessments.append({
            "device_id": device.id,
            "hostname": device.hostname or "Unknown device",
            "device_type": device.device_type,
            "network_name": device.network.name if device.network else None,
            "ip_addresses": ip_addresses,
            "trust_state": device.trust_state,
            "identity_state": device.identity_state,
            "risk_score": score,
            "risk_level": level,
            "risk_factors": factors,
            "endpoint_coverage": coverage,
            "coverage_note": coverage_note,
            "review_recommended": score >= 30 or bool(device_findings),
        })

    assessments.sort(key=lambda item: (item["risk_score"], item["hostname"]), reverse=True)
    return {
        "engine": "explainable_rules_baseline_v1",
        "model_status": "not_trained",
        "prediction_type": "risk_triage_not_breach_probability",
        "training_readiness": "A supervised Random Forest requires a reviewed, labelled history of confirmed leak and non-leak outcomes. The current database stores only the latest endpoint snapshot.",
        "generated_at": datetime.now(timezone.utc).isoformat(),
        "count": len(assessments),
        "assessments": assessments,
        "limitations": [
            "Risk scores are prioritisation indicators, not proof of compromise or a probability of data leakage.",
            "Wildcard listening sockets are not necessarily reachable from the internet; firewall and routing evidence is required.",
            "Devices without an endpoint agent have reduced assessment coverage.",
        ],
    }
