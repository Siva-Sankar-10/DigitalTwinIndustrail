import asyncio
import logging
from contextlib import asynccontextmanager

from fastapi import FastAPI, Request
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse

from app.api.routes.system import router as system_router
from app.api.routes.devices import router as devices_router
from app.api.routes.discovery import router as discovery_router
from app.api.routes.topology import router as topology_router
from app.core.config import get_settings
from app.services.discovery_monitor import discovery_monitor_loop
from app.core.logging_config import configure_logging


configure_logging()

logger = logging.getLogger(__name__)
settings = get_settings()


@asynccontextmanager
async def lifespan(app: FastAPI):
    logger.info(
        "%s starting in %s mode",
        settings.app_name,
        settings.app_env,
    )

    monitor_task = asyncio.create_task(
        discovery_monitor_loop(),
        name="twinguard-discovery-monitor",
    )

    try:
        yield
    finally:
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
    allow_headers=["Content-Type", "Authorization"],
)

app.include_router(system_router)
app.include_router(devices_router)
app.include_router(discovery_router)
app.include_router(topology_router)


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

