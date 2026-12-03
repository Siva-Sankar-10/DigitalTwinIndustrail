import hashlib
import json
import secrets
from datetime import datetime, timezone
from uuid import uuid4

from fastapi import APIRouter, Depends, Header, HTTPException, status
from pydantic import BaseModel, ConfigDict, Field
from sqlalchemy.orm import Session

from app.db.session import get_db
from app.core.config import Settings
from app.core.auth import require_admin_access
from app.api.routes.auth import require_current_user
from app.models.endpoint import EndpointAgent, EndpointSnapshot
from app.models.operations import RemoteAction
from app.schemas.endpoint import (
    EndpointEnrollmentRequest,
    EndpointEnrollmentResponse,
    EndpointTelemetryRequest,
)


router = APIRouter(prefix="/api/v1/endpoint", tags=["Endpoint Security"])

MAX_SNAPSHOT_BYTES = 1_000_000


def _token_hash(token: str) -> str:
    return hashlib.sha256(token.encode("utf-8")).hexdigest()


def _authenticate_agent(x_agent_id, authorization, db):
    if not x_agent_id or not authorization:
        raise HTTPException(status_code=401, detail="Agent authentication required", headers={"WWW-Authenticate": "Bearer"})
    scheme, separator, token = authorization.partition(" ")
    if not separator or scheme.lower() != "bearer" or not token:
        raise HTTPException(status_code=401, detail="Invalid authorization header", headers={"WWW-Authenticate": "Bearer"})
    agent = db.get(EndpointAgent, x_agent_id)
    if agent is None or agent.status != "active" or not secrets.compare_digest(agent.token_hash, _token_hash(token)):
        raise HTTPException(status_code=401, detail="Invalid agent credentials", headers={"WWW-Authenticate": "Bearer"})
    return agent


class RemoteActionResult(BaseModel):
    model_config = ConfigDict(extra="forbid")
    result: dict = Field(default_factory=dict)
    error: str | None = Field(default=None, max_length=500)


@router.post(
    "/enroll",
    response_model=EndpointEnrollmentResponse,
    status_code=status.HTTP_201_CREATED,
)
def enroll_endpoint(
    payload: EndpointEnrollmentRequest,
    x_enrollment_key: str | None = Header(default=None),
    db: Session = Depends(get_db),
):
    expected_key = Settings().enrollment_key

    if not expected_key:
        raise HTTPException(
            status_code=503,
            detail="Endpoint enrollment is not configured",
        )

    if not x_enrollment_key or not secrets.compare_digest(
        x_enrollment_key, expected_key
    ):
        raise HTTPException(
            status_code=401,
            detail="Invalid enrollment key",
        )

    token = "tge_" + secrets.token_urlsafe(32)

    agent = EndpointAgent(
        id=str(uuid4()),
        hostname=payload.hostname,
        operating_system=payload.operating_system,
        os_release=payload.os_release,
        architecture=payload.architecture,
        token_hash=_token_hash(token),
        status="active",
    )

    try:
        db.add(agent)
        db.commit()
        db.refresh(agent)
    except Exception:
        db.rollback()
        raise

    return EndpointEnrollmentResponse(
        agent_id=agent.id,
        token=token,
        message="Agent enrolled. Store this token securely; it is shown only once.",
    )


@router.post("/telemetry")
def receive_endpoint_telemetry(
    payload: EndpointTelemetryRequest,
    x_agent_id: str | None = Header(default=None),
    authorization: str | None = Header(default=None),
    db: Session = Depends(get_db),
):
    agent = _authenticate_agent(x_agent_id, authorization, db)

    snapshot_data = payload.model_dump(mode="json")
    serialized = json.dumps(
        snapshot_data,
        separators=(",", ":"),
    ).encode("utf-8")

    if len(serialized) > MAX_SNAPSHOT_BYTES:
        raise HTTPException(
            status_code=413,
            detail="Telemetry snapshot exceeds the 1 MB limit",
        )

    existing = (
        db.query(EndpointSnapshot)
        .filter(EndpointSnapshot.agent_id == agent.id)
        .first()
    )

    now = datetime.now(timezone.utc)

    try:
        if existing is None:
            existing = EndpointSnapshot(
                agent_id=agent.id,
                collected_at=payload.collected_at,
                received_at=now,
                payload=snapshot_data,
            )
            db.add(existing)
        else:
            existing.collected_at = payload.collected_at
            existing.received_at = now
            existing.payload = snapshot_data

        agent.hostname = payload.host.hostname
        agent.operating_system = payload.host.operating_system
        agent.os_release = payload.host.os_release
        agent.architecture = payload.host.architecture
        agent.last_seen_at = now

        db.commit()
    except Exception:
        db.rollback()
        raise

    return {
        "accepted": True,
        "agent_id": agent.id,
        "received_at": now.isoformat(),
        "process_count": len(payload.processes),
        "connection_count": len(payload.connections),
        "storage": "latest_snapshot_only",
    }


@router.get("/virtual-ports")
def list_virtual_ports(
    _: None = Depends(require_admin_access),
    __: dict = Depends(require_current_user),
    db: Session = Depends(get_db),
):
    agents = db.query(EndpointAgent).filter(EndpointAgent.status == "active").order_by(EndpointAgent.hostname.asc()).all()
    results = []
    for agent in agents:
        snapshot = db.query(EndpointSnapshot).filter(EndpointSnapshot.agent_id == agent.id).first()
        payload = snapshot.payload if snapshot and isinstance(snapshot.payload, dict) else {}
        interfaces = payload.get("network_interfaces") or []
        ports = payload.get("listening_ports") or []
        results.append({
            "agent_id": agent.id,
            "hostname": agent.hostname,
            "last_seen_at": agent.last_seen_at.isoformat() if agent.last_seen_at else None,
            "collected_at": snapshot.collected_at.isoformat() if snapshot else None,
            "virtual_interfaces": [
                item for item in interfaces
                if isinstance(item, dict)
                and item.get("is_virtual")
                and item.get("virtual_type") != "hyper-v"
            ],
            "physical_or_unclassified_interfaces": [
                item for item in interfaces
                if isinstance(item, dict)
                and not item.get("is_virtual")
                and not any(marker in str(item.get("name", "")).casefold() for marker in (
                    "vethernet", "hyper-v", "hyperv", "default switch", "vmswitch",
                ))
            ],
            "listening_ports": ports,
            "data_available": snapshot is not None,
        })
    return {"agents": results, "note": "Virtual adapter classification is name-pattern based. Listening ports are host socket observations, not physical switch ports."}


@router.get("/commands/poll")
def poll_remote_command(
    x_agent_id: str | None = Header(default=None),
    authorization: str | None = Header(default=None),
    db: Session = Depends(get_db),
):
    agent = _authenticate_agent(x_agent_id, authorization, db)
    action = (
        db.query(RemoteAction)
        .filter(RemoteAction.agent_id == agent.id, RemoteAction.status == "queued")
        .order_by(RemoteAction.created_at.asc())
        .first()
    )
    if action is None:
        return {"action": None}
    action.status = "claimed"
    action.claimed_at = datetime.now(timezone.utc)
    db.commit()
    return {"action": {"id": action.id, "action_type": action.action_type, "payload": action.payload or {}}}


@router.post("/commands/{action_id}/result")
def submit_remote_command_result(
    action_id: str,
    payload: RemoteActionResult,
    x_agent_id: str | None = Header(default=None),
    authorization: str | None = Header(default=None),
    db: Session = Depends(get_db),
):
    agent = _authenticate_agent(x_agent_id, authorization, db)
    action = db.get(RemoteAction, action_id)
    if action is None or action.agent_id != agent.id:
        raise HTTPException(status_code=404, detail="Remote action not found")
    if action.status != "claimed":
        raise HTTPException(status_code=409, detail="Remote action is not awaiting a result")
    encoded = json.dumps(payload.model_dump(), separators=(",", ":")).encode("utf-8")
    if len(encoded) > 128_000:
        raise HTTPException(status_code=413, detail="Remote action result exceeds 128 KB")
    action.result = payload.result
    action.error = payload.error
    action.status = "failed" if payload.error else "completed"
    action.completed_at = datetime.now(timezone.utc)
    db.commit()
    return {"accepted": True, "action_id": action.id, "status": action.status}


@router.get("/agents")
def list_endpoint_agents(
    _: None = Depends(require_admin_access),
    __: dict = Depends(require_current_user),
    db: Session = Depends(get_db),
):
    agents = db.query(EndpointAgent).order_by(EndpointAgent.hostname.asc()).all()
    results = []
    for agent in agents:
        snapshot = db.query(EndpointSnapshot).filter(EndpointSnapshot.agent_id == agent.id).first()
        results.append({
            "id": agent.id,
            "hostname": agent.hostname,
            "operating_system": agent.operating_system,
            "os_release": agent.os_release,
            "architecture": agent.architecture,
            "status": agent.status,
            "last_seen_at": agent.last_seen_at.isoformat() if agent.last_seen_at else None,
            "has_snapshot": snapshot is not None,
        })
    return results


@router.get("/agents/{agent_id}/snapshot")
def get_endpoint_agent_snapshot(
    agent_id: str,
    _: None = Depends(require_admin_access),
    __: dict = Depends(require_current_user),
    db: Session = Depends(get_db),
):
    agent = db.get(EndpointAgent, agent_id)
    if agent is None:
        raise HTTPException(status_code=404, detail="Endpoint agent not found")
    snapshot = db.query(EndpointSnapshot).filter(EndpointSnapshot.agent_id == agent.id).first()
    if snapshot is None:
        raise HTTPException(status_code=404, detail="No telemetry snapshot is available")
    return {
        "agent_id": agent.id,
        "hostname": agent.hostname,
        "collected_at": snapshot.collected_at.isoformat(),
        "payload": snapshot.payload,
    }
