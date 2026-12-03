import ipaddress
import platform
import subprocess
from datetime import datetime, timezone
from uuid import uuid4

from fastapi import APIRouter, Depends, HTTPException, Query, status
from sqlalchemy.orm import Session, selectinload

from app.db.session import get_db
from app.api.routes.auth import require_roles
from app.models import AuditEvent, Device, DeviceInterface, DeviceObservation, Network
from app.schemas.devices import (
    DeviceTrustUpdate,
    DeviceObservationCreate,
    DeviceObservationRead,
    DeviceRead,
    DeviceRegistrationResponse,
    ManualDeviceCreate,
    NetworkCreate,
    NetworkRead,
    NetworkUpdate,
)
from app.services.device_identity import IdentityMatchDecision
from app.services.device_registry import register_device_observation, reconcile_device_statuses
from app.services.network_discovery import get_local_networks


router = APIRouter(prefix="/api/v1", tags=["Network Inventory"])


@router.post(
    "/networks",
    response_model=NetworkRead,
    status_code=status.HTTP_201_CREATED,
)
def create_network(
    payload: NetworkCreate,
    _: dict = Depends(require_roles("network_admin", "admin")),
    db: Session = Depends(get_db),
):
    network = Network(**payload.model_dump())

    db.add(network)
    db.commit()
    db.refresh(network)

    return network


@router.patch("/networks/{network_id}", response_model=NetworkRead)
def update_network(
    network_id: str,
    payload: NetworkUpdate,
    actor: dict = Depends(require_roles("network_admin", "admin")),
    db: Session = Depends(get_db),
):
    network = db.get(Network, network_id)
    if network is None:
        raise HTTPException(status_code=404, detail="Network not found")
    for field, value in payload.model_dump(exclude_unset=True).items():
        setattr(network, field, value)
    db.add(AuditEvent(
        actor=actor.get("username", "unknown"),
        action="network_update",
        target=network.id,
        outcome="success",
        details={"fields": sorted(payload.model_dump(exclude_unset=True).keys())},
    ))
    db.commit()
    db.refresh(network)
    return network


@router.delete("/networks/{network_id}", status_code=status.HTTP_204_NO_CONTENT)
def delete_network(
    network_id: str,
    actor: dict = Depends(require_roles("network_admin", "admin")),
    db: Session = Depends(get_db),
):
    network = db.get(Network, network_id)
    if network is None:
        raise HTTPException(status_code=404, detail="Network not found")
    db.add(AuditEvent(
        actor=actor.get("username", "unknown"),
        action="network_delete",
        target=network.id,
        outcome="success",
        details={"name": network.name},
    ))
    db.delete(network)
    db.commit()
    return None


@router.get("/networks", response_model=list[NetworkRead])
def list_networks(db: Session = Depends(get_db)):
    current_candidates = get_local_networks()
    current_keys = {item.identity_key for item in current_candidates}
    current_cidrs = {item.cidr for item in current_candidates}
    networks = db.query(Network).order_by(Network.name.asc()).all()

    # Backfill legacy rows from their subnet only when there is no newer
    # identity key. This keeps existing saved networks visible after upgrade.
    results = []
    for network in networks:
        connected = (
            network.identity_key in current_keys
            if network.identity_key
            else network.cidr in current_cidrs
        )
        data = NetworkRead.model_validate(network).model_dump()
        data["connected_now"] = connected
        results.append(data)

    return results


@router.get("/devices", response_model=list[DeviceRead])
def list_devices(
    network_id: str | None = None,
    device_status: str | None = Query(
        default=None,
        alias="status",
        pattern="^(active|cached|offline|unknown)$",
    ),
    identity_state: str | None = Query(
        default=None,
        pattern="^(new|identified)$",
    ),
    limit: int = Query(default=100, ge=1, le=200),
    offset: int = Query(default=0, ge=0),
    db: Session = Depends(get_db),
):
    query = db.query(Device).options(
        selectinload(Device.interfaces)
    )

    if network_id:
        query = query.filter(Device.network_id == network_id)
    if device_status:
        query = query.filter(Device.status == device_status)
    if identity_state:
        query = query.filter(Device.identity_state == identity_state)
    return (
        query.order_by(Device.updated_at.desc())
        .offset(offset)
        .limit(limit)
        .all()
    )


@router.post("/devices/manual", status_code=status.HTTP_201_CREATED)
def add_device_by_icmp(
    payload: ManualDeviceCreate,
    actor: dict = Depends(require_roles("network_admin", "admin")),
    db: Session = Depends(get_db),
):
    """Add one operator-entered private IP and make one bounded ICMP echo check."""
    network = db.get(Network, payload.network_id)
    if network is None:
        raise HTTPException(status_code=404, detail="Saved network not found")
    if not network.cidr:
        raise HTTPException(status_code=422, detail="Set a CIDR on the saved network before adding a device")
    try:
        subnet = ipaddress.ip_network(network.cidr, strict=False)
        address = ipaddress.ip_address(payload.ip_address)
    except ValueError as exc:
        raise HTTPException(status_code=422, detail="The saved network CIDR or device IP is invalid") from exc
    if not subnet.is_private or address not in subnet:
        raise HTTPException(status_code=422, detail="The device IP must be inside this saved private network")

    arguments = ["ping", "-n", "1", "-w", "1000", str(address)] if platform.system() == "Windows" else ["ping", "-c", "1", "-W", "1", str(address)]
    started_at = datetime.now(timezone.utc)
    try:
        response = subprocess.run(arguments, capture_output=True, text=True, timeout=2, check=False)
        reachable = response.returncode == 0
    except (OSError, subprocess.TimeoutExpired):
        reachable = False
    observed_at = datetime.now(timezone.utc)

    device = (
        db.query(Device)
        .join(DeviceInterface)
        .filter(Device.network_id == network.id, DeviceInterface.ip_address == str(address))
        .first()
    )
    created = device is None
    if device is None:
        device = Device(
            id=str(uuid4()),
            network_id=network.id,
            hostname=payload.hostname,
            device_type=payload.device_type,
            identity_state="identified" if payload.hostname else "new",
            status="active" if reachable else "offline",
            trust_state="untrusted",
            first_seen_at=observed_at,
            last_seen_at=observed_at if reachable else None,
            last_positive_seen_at=observed_at if reachable else None,
        )
        db.add(device)
        db.flush()
        db.add(DeviceInterface(
            id=str(uuid4()),
            device_id=device.id,
            ip_address=str(address),
            interface_name="operator-entered",
            is_primary=True,
        ))
    else:
        device.hostname = payload.hostname or device.hostname
        device.device_type = payload.device_type
        device.status = "active" if reachable else "offline"
        device.last_seen_at = observed_at if reachable else device.last_seen_at
        device.last_positive_seen_at = observed_at if reachable else device.last_positive_seen_at

    db.add(DeviceObservation(
        id=str(uuid4()),
        device_id=device.id,
        source="manual_icmp_echo",
        confidence=100 if reachable else 40,
        details=("One ICMP echo request received a reply." if reachable else "One bounded ICMP echo request received no reply; this does not prove the device is offline."),
        observed_at=observed_at,
    ))
    db.add(AuditEvent(
        actor=actor.get("username", "unknown"),
        action="manual_device_icmp_check",
        target=str(address),
        outcome="reachable" if reachable else "no_reply",
        details={"network_id": network.id, "device_id": device.id, "created": created, "protocol": "ICMP echo", "duration_ms": int((observed_at - started_at).total_seconds() * 1000)},
    ))
    db.commit()
    db.refresh(device)
    return {
        "device": DeviceRead.model_validate(device).model_dump(mode="json"),
        "created": created,
        "icmp_reachable": reachable,
        "checked_at": observed_at.isoformat(),
        "note": "ICMP reachability only; it does not identify switch ports or retrieve router configuration.",
    }

@router.post("/devices/reconcile-status")
def reconcile_device_status(
    network_id: str | None = None,
    _: dict = Depends(require_roles("analyst", "network_admin", "admin")),
    db: Session = Depends(get_db),
):
    if network_id and db.get(Network, network_id) is None:
        raise HTTPException(
            status_code=404,
            detail="Network not found",
        )

    try:
        result = reconcile_device_statuses(
            db,
            network_id=network_id,
        )
        db.commit()
        return result
    except Exception:
        db.rollback()
        raise


@router.get("/devices/{device_id}", response_model=DeviceRead)
def get_device(
    device_id: str,
    db: Session = Depends(get_db),
):
    device = (
        db.query(Device)
        .options(selectinload(Device.interfaces))
        .filter(Device.id == device_id)
        .first()
    )

    if device is None:
        raise HTTPException(
            status_code=404,
            detail="Device not found",
        )

    return device


@router.post("/devices/{device_id}/trust")
def set_device_trust(
    device_id: str,
    payload: DeviceTrustUpdate,
    actor: dict = Depends(require_roles("network_admin", "admin")),
    db: Session = Depends(get_db),
):
    device = db.get(Device, device_id)
    if device is None:
        raise HTTPException(status_code=404, detail="Device not found")
    device.trust_state = "trusted" if payload.trusted else "untrusted"
    db.add(AuditEvent(
        actor=actor.get("username", "unknown"),
        action="device_trust_change",
        target=device.id,
        outcome=device.trust_state,
        details={"device_type": device.device_type},
    ))
    db.commit()
    db.refresh(device)
    return DeviceRead.model_validate(device).model_dump(mode="json")


@router.get(
    "/devices/{device_id}/observations",
    response_model=list[DeviceObservationRead],
)
def get_device_observations(
    device_id: str,
    limit: int = Query(default=100, ge=1, le=500),
    offset: int = Query(default=0, ge=0),
    db: Session = Depends(get_db),
):
    if db.get(Device, device_id) is None:
        raise HTTPException(
            status_code=404,
            detail="Device not found",
        )

    return (
        db.query(DeviceObservation)
        .filter(DeviceObservation.device_id == device_id)
        .order_by(DeviceObservation.observed_at.desc())
        .offset(offset)
        .limit(limit)
        .all()
    )


@router.post(
    "/devices/observations",
    response_model=DeviceRegistrationResponse,
)
def submit_device_observation(
    payload: DeviceObservationCreate,
    _: dict = Depends(require_roles("analyst", "network_admin", "admin")),
    db: Session = Depends(get_db),
):
    try:
        result = register_device_observation(
            db,
            **payload.model_dump(),
        )

        if result.decision == IdentityMatchDecision.REVIEW_REQUIRED:
            raise HTTPException(
                status_code=409,
                detail={
                    "decision": result.decision.value,
                    "message": result.message,
                    "candidate_device_ids": list(
                        result.candidate_device_ids
                    ),
                },
            )

        if result.device is None:
            raise HTTPException(
                status_code=422,
                detail="Device identity could not be resolved",
            )

        db.commit()
        db.refresh(result.device)

        return DeviceRegistrationResponse(
            decision=result.decision.value,
            created=result.created,
            message=result.message,
            device=result.device,
        )

    except LookupError as exc:
        db.rollback()
        raise HTTPException(
            status_code=404,
            detail=str(exc),
        ) from exc

    except ValueError as exc:
        db.rollback()
        raise HTTPException(
            status_code=422,
            detail=str(exc),
        ) from exc

    except HTTPException:
        db.rollback()
        raise

    except Exception:
        db.rollback()
        raise
