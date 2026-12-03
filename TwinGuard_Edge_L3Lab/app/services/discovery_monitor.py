import asyncio
import logging

from app.db.session import SessionLocal
from app.services.network_discovery import get_local_networks


logger = logging.getLogger(__name__)
MONITOR_INTERVAL_SECONDS = 30


async def discovery_monitor_loop():
    # Give the API time to finish starting before the first automatic scan.
    await asyncio.sleep(MONITOR_INTERVAL_SECONDS)

    while True:
        cycle_started = asyncio.get_running_loop().time()

        try:
            candidates = get_local_networks()

            for candidate in candidates:
                if not candidate.is_up or not candidate.scan_eligible:
                    continue

                db = SessionLocal()
                try:
                    # Import locally to avoid an application startup import cycle.
                    from app.api.routes.discovery import (
                        ScanRequest,
                        _scan_local_network,
                    )

                    result = await _scan_local_network(
                        ScanRequest(
                            interface_name=candidate.interface_name
                        ),
                        db,
                    )

                    logger.info(
                        "Automatic discovery completed: interface=%s "
                        "cidr=%s status=%s responses=%s",
                        candidate.interface_name,
                        candidate.cidr,
                        result.get("status"),
                        result.get("icmp_responses"),
                    )
                except Exception:
                    logger.exception(
                        "Automatic discovery failed for interface %s",
                        candidate.interface_name,
                    )
                finally:
                    db.close()

        except Exception:
            logger.exception("Automatic discovery cycle failed")

        elapsed = asyncio.get_running_loop().time() - cycle_started
        delay = max(0.0, MONITOR_INTERVAL_SECONDS - elapsed)

        if elapsed > MONITOR_INTERVAL_SECONDS:
            logger.warning(
                "Discovery cycle took %.2f seconds; next cycle starts "
                "after completion to prevent overlapping scans.",
                elapsed,
            )

        await asyncio.sleep(delay)
