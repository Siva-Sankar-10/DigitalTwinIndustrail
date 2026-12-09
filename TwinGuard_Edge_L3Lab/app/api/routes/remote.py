from datetime import datetime, timezone
from typing import Literal

from fastapi import APIRouter, Depends, HTTPException, status
from pydantic import BaseModel, ConfigDict, Field
from sqlalchemy.orm import Session

from app.db.session import get_db
from app.api.routes.auth import require_roles
from app.models.endpoint import EndpointAgent
from app.models.operations import RemoteAction

router = APIRouter(prefix="/api/v1/remote", tags=["Remote Management"])
ALLOWED_ACTIONS = {
    "refresh_inventory",
    "collect_network_diagnostics",
    "list_services",
    "list_listening_ports",
}


class RemoteActionCreate(BaseModel):
    model_config = ConfigDict(extra="forbid")
    agent_id: str = Field(min_length=36, max_length=36)
    action_type: Literal[
        "refresh_inventory",
        "collect_network_diagnostics",
        "list_services",
        "list_listening_ports",
    ]



@router.post("/actions", status_code=status.HTTP_201_CREATED)
def create_remote_action(
    payload: RemoteActionCreate,
    _: dict = Depends(require_roles("network_admin", "admin")),
    db: Session = Depends(get_db),
):
    agent = db.get(EndpointAgent, payload.agent_id)
    if agent is None or agent.status != "active":
        raise HTTPException(status_code=404, detail="Active endpoint agent not found")
    action = RemoteAction(agent_id=agent.id, action_type=payload.action_type, payload={}, status="queued")
    db.add(action)
    db.commit()
    db.refresh(action)
    return {
        "id": action.id,
        "agent_id": action.agent_id,
        "action_type": action.action_type,
        "status": action.status,
        "created_at": action.created_at.isoformat(),
        "execution_policy": "allowlisted_read_only_operations_only",
    }


@router.get("/actions")
def list_remote_actions(
    _: dict = Depends(require_roles("network_admin", "admin")),
    db: Session = Depends(get_db),
):
    actions = db.query(RemoteAction).order_by(RemoteAction.created_at.desc()).limit(100).all()
    results = []
    for item in actions:
        agent = db.get(EndpointAgent, item.agent_id)
        results.append({
            "id": item.id,
            "agent_id": item.agent_id,
            "agent_hostname": agent.hostname if agent else None,
            "action_type": item.action_type,
            "status": item.status,
            "payload": item.payload or {},
            "created_at": item.created_at.isoformat(),
            "claimed_at": item.claimed_at.isoformat() if item.claimed_at else None,
            "completed_at": item.completed_at.isoformat() if item.completed_at else None,
            "result": item.result,
            "error": item.error,
        })
    return results
