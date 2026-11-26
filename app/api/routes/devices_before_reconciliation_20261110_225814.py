from fastapi import APIRouter, Depends, HTTPException, Query, status
from sqlalchemy.orm import Session, selectinload

from app.db.session import get_db
from app.models import Device, DeviceObservation, Network
from app.schemas.devices import (
    DeviceObservationCreate,
    DeviceObservationRead,
    DeviceRead,
    DeviceRegistrationResponse,
    NetworkCreate,
    NetworkRead,
)
from app.services.device_identity import IdentityMatchDecision
from app.services.device_registry import register_device_observation


router = APIRouter(prefix="/api/v1", tags=["Network Inventory"])


@router.post(
    "/networks",
    response_model=NetworkRead,
    status_code=status.HTTP_201_CREATED,
)
def create_network(
    payload: NetworkCreate,
    db: Session = Depends(get_db),
):
    network = Network(**payload.model_dump())

    db.add(network)
    db.commit()
    db.refresh(network)

    return network


@router.get("/networks", response_model=list[NetworkRead])
def list_networks(db: Session = Depends(get_db)):
    return (
        db.query(Network)
        .order_by(Network.name.asc())
        .all()
    )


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
        query = query.filter(
            Device.identity_state == identity_state
        )

    return (
        query.order_by(Device.updated_at.desc())
        .offset(offset)
        .limit(limit)
        .all()
    )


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