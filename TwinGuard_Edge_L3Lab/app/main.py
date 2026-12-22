import asyncio
import ipaddress
import logging
from contextlib import asynccontextmanager

from fastapi import Depends, FastAPI, Request
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import FileResponse, JSONResponse
from fastapi.staticfiles import StaticFiles
from pathlib import Path
from urllib.parse import urlsplit

from app.api.routes.system import router as system_router
from app.api.routes.devices import router as devices_router
from app.api.routes.discovery import router as discovery_router
from app.api.routes.topology import router as topology_router
from app.api.routes.endpoint import router as endpoint_router
from app.api.routes.security import router as security_router
from app.api.routes.remote import router as remote_router
from app.api.routes.sandbox import router as sandbox_router
from app.api.routes.monitoring import router as monitoring_router
from app.api.routes.l3 import router as l3_router
from app.api.routes.auth import router as auth_router
from app.api.routes.auth import require_current_user
from app.core.config import Settings, get_settings
from app.services.discovery_monitor import discovery_monitor_loop
from app.db.init_db import initialize_database
from app.core.logging_config import configure_logging


configure_logging()

logger = logging.getLogger(__name__)
settings = get_settings()


@asynccontextmanager
async def lifespan(app: FastAPI):
    initialize_database()
    logger.info(
        "%s starting in %s mode",
        settings.app_name,
        settings.app_env,
    )

    monitor_task = None
    if settings.automatic_discovery_enabled:
        monitor_task = asyncio.create_task(
            discovery_monitor_loop(),
            name="twinguard-discovery-monitor",
        )
    else:
        logger.info("Automatic network discovery is disabled by default")

    try:
        yield
    finally:
        if monitor_task is not None:
            monitor_task.cancel()
            try:
                await monitor_task
            except asyncio.CancelledError:
                pass

        logger.info("%s shutting down", settings.app_name)


app = FastAPI(
    title=settings.app_name,
    version=settings.app_version,
    description=(
        "Offline-first enterprise network intelligence "
        "and remote infrastructure monitoring platform."
    ),
    lifespan=lifespan,
)

# Development only: allow local Flutter Web origins.
# Native Android requests do not use browser CORS.
app.add_middleware(
    CORSMiddleware,
    allow_origin_regex=r"^http://(localhost|127\.0\.0\.1)(:\d+)?$",
    allow_credentials=False,
    allow_methods=["GET", "POST", "OPTIONS"],
    allow_headers=["Content-Type", "Authorization", "X-Admin-Key", "X-Agent-ID", "X-Enrollment-Key"],
)

app.include_router(system_router)
app.include_router(auth_router)
_authenticated = [Depends(require_current_user)]
app.include_router(devices_router, dependencies=_authenticated)
app.include_router(discovery_router, dependencies=_authenticated)
app.include_router(topology_router, dependencies=_authenticated)
app.include_router(endpoint_router)
app.include_router(security_router, dependencies=_authenticated)
app.include_router(remote_router, dependencies=_authenticated)
app.include_router(sandbox_router, dependencies=_authenticated)
app.include_router(monitoring_router, dependencies=_authenticated)
app.include_router(l3_router, dependencies=_authenticated)


def _is_local_development_browser(request: Request, access_settings: Settings) -> bool:
    """Allow loopback browsers and configured lab-subnet clients in development only."""
    if access_settings.app_env.strip().casefold() not in {"development", "dev"}:
        return False

    client_host = request.client.host if request.client else ""
    try:
        client_ip = ipaddress.ip_address(client_host)
    except ValueError:
        return False

    if client_ip.is_loopback:
        source = request.headers.get("origin", "").strip()
        if not source:
            source = request.headers.get("referer", "").strip()
        if not source:
            return False
        try:
            parsed = urlsplit(source)
            return (
                parsed.scheme == "http"
                and parsed.hostname in {"localhost", "127.0.0.1", "::1"}
            )
        except ValueError:
            return False

    if not client_ip.is_private:
        return False

    for raw_network in access_settings.management_cidrs.split(","):
        value = raw_network.strip()
        if not value:
            continue
        try:
            network = ipaddress.ip_network(value, strict=False)
        except ValueError:
            continue
        if client_ip in network:
            return True
    return False


@app.middleware("http")
async def tailscale_identity_guard(request: Request, call_next):
    """Require an allowlisted Serve identity for browser/API access in tailnet mode.

    Agent enrollment, telemetry and command polling/results retain their own
    enrollment-key or per-agent bearer-token authentication.
    """
    if request.method == "OPTIONS":
        return await call_next(request)

    path = request.url.path
    if path.startswith("/api/v1/"):
        agent_auth_paths = {
            "/api/v1/endpoint/enroll",
            "/api/v1/endpoint/telemetry",
            "/api/v1/endpoint/commands/poll",
        }
        is_agent_result = path.startswith("/api/v1/endpoint/commands/") and path.endswith("/result")
        # This diagnostic endpoint deliberately reports only boolean state; it
        # never returns the identity header value or any configured secret.
        if (
            path not in agent_auth_paths
            and not is_agent_result
            and path not in {"/api/v1/auth/status", "/api/v1/auth/login"}
        ):
            access_settings = Settings()
            if access_settings.tailscale_trust_identity_headers:
                identity = request.headers.get("Tailscale-User-Login", "").strip().casefold()
                allowed = {
                    item.strip().casefold()
                    for item in access_settings.tailscale_admin_users.split(",")
                    if item.strip()
                }
                local_dev_browser = _is_local_development_browser(
                    request,
                    access_settings,
                )
                authorization = request.headers.get("authorization", "")
                scheme, separator, token = authorization.partition(" ")
                valid_user_session = False
                if separator and scheme.casefold() == "bearer":
                    from app.services.user_auth import verify_session_token

                    valid_user_session = verify_session_token(token) is not None
                if (
                    not local_dev_browser
                    and not valid_user_session
                    and (not identity or identity not in allowed)
                ):
                    return JSONResponse(
                        status_code=401,
                        content={"detail": "An allowlisted Tailscale identity is required."},
                    )

    return await call_next(request)


@app.exception_handler(Exception)
async def unhandled_exception_handler(
    request: Request,
    exc: Exception,
):
    logger.exception(
        "Unhandled error on %s %s",
        request.method,
        request.url.path,
    )

    return JSONResponse(
        status_code=500,
        content={
            "detail": "An unexpected server error occurred."
        },
    )

@app.get("/api/v1/auth/status", include_in_schema=True, tags=["Authentication"])
def authentication_status(request: Request):
    """Safe diagnostic for reverse-proxy identity configuration.

    Does not disclose the caller identity, admin key, enrollment key, or allowlist.
    """
    access_settings = Settings()
    login = request.headers.get("Tailscale-User-Login", "").strip().casefold()
    allowed_users = {
        item.strip().casefold()
        for item in access_settings.tailscale_admin_users.split(",")
        if item.strip()
    }
    return {
        "tailscale_identity_mode": access_settings.tailscale_trust_identity_headers,
        "identity_header_present": bool(login),
        "admin_allowlist_configured": bool(allowed_users),
        "identity_authorized": bool(login and login in allowed_users),
        "admin_key_configured": bool(access_settings.admin_api_key),
        "note": "Only boolean configuration status is returned; no identity or secret values are disclosed.",
    }



# Serve the production Flutter Web build from the same origin as the API.
# This lets a phone browser use the tailnet HTTPS URL without hard-coded localhost URLs.
WEB_BUILD_DIR = Path(__file__).resolve().parents[1] / "frontend" / "build" / "web"
if WEB_BUILD_DIR.is_dir() and (WEB_BUILD_DIR / "index.html").is_file():
    app.mount("/assets", StaticFiles(directory=WEB_BUILD_DIR / "assets"), name="flutter-assets")

    @app.get("/{full_path:path}", include_in_schema=False)
    def flutter_web_app(full_path: str):
        if full_path.startswith(("api/", "docs", "redoc", "openapi.json", "health")):
            return JSONResponse(status_code=404, content={"detail": "Not found"})
        requested = (WEB_BUILD_DIR / full_path).resolve()
        if requested.is_relative_to(WEB_BUILD_DIR.resolve()) and requested.is_file():
            return FileResponse(requested)
        return FileResponse(WEB_BUILD_DIR / "index.html")


