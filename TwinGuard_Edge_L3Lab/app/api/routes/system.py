import logging
from pathlib import Path

from fastapi import APIRouter, Depends, HTTPException
from fastapi.responses import FileResponse
from sqlalchemy import text
from sqlalchemy.exc import SQLAlchemyError
from sqlalchemy.orm import Session

from app.core.config import get_settings
from app.db.session import get_db
from app.schemas.system import RootResponse, HealthResponse


logger = logging.getLogger(__name__)

router = APIRouter()


@router.get("/", tags=["System"])
def root():
    # Serve the Flutter web application at the site root when a release build
    # is present. Keep backend metadata available at /api/v1/system.
    web_index = (
        Path(__file__).resolve().parents[3]
        / "frontend"
        / "build"
        / "web"
        / "index.html"
    )
    if web_index.is_file():
        return FileResponse(web_index)

    settings = get_settings()
    return RootResponse(
        name=settings.app_name,
        version=settings.app_version,
        environment=settings.app_env,
        message="TwinGuard Edge backend is running. Build the Flutter web frontend to serve the dashboard at /.",
    )


@router.get("/health", response_model=HealthResponse, tags=["System"])
def health(db: Session = Depends(get_db)):
    settings = get_settings()

    try:
        db.execute(text("SELECT 1"))

    except SQLAlchemyError:
        logger.exception("Database health check failed")

        raise HTTPException(
            status_code=503,
            detail="Database unavailable",
        )

    return HealthResponse(
        status="healthy",
        database="connected",
        version=settings.app_version,
    )


@router.get("/api/v1/system", tags=["System"])
def system_info():
    settings = get_settings()

    return {
        "application": settings.app_name,
        "version": settings.app_version,
        "environment": settings.app_env,
        "monitoring_mode": settings.monitoring_mode,
        "tailscale_enabled": settings.tailscale_enabled,
        "phase": 3,
        "capabilities": {
            "database_foundation": True,
            "network_discovery": True,
            "endpoint_security": True,
            "virtual_interface_inventory": True,
            "endpoint_listening_port_inventory": True,
            "sandbox_failure_simulation": True,
            "allowlisted_remote_diagnostics": True,
            "snmp_monitoring": True,
            "snmpv3_read_only": True,
            "snmp_configuration_writes": False,
            "application_user_auth": True,
            "threat_level_popup": True,
            "physical_switch_port_status": False,
            "remote_desktop_or_arbitrary_shell": False,
            "remote_site_monitoring": False,
            "tailscale_integration": settings.tailscale_enabled,
            "tailscale_identity_auth": settings.tailscale_trust_identity_headers,
        },
    }
