from pathlib import Path
from datetime import datetime
import shutil
import re
import sys

ROOT = Path.cwd()
stamp = datetime.now().strftime("%Y%m%d_%H%M%S")

files = [
    ROOT / "app" / "main.py",
    ROOT / "app" / "api" / "routes" / "discovery.py",
    ROOT / "app" / "services" / "device_registry.py",
]

for path in files:
    if not path.is_file():
        raise SystemExit(f"Required file not found: {path}")

db = ROOT / "data" / "twinguard.db"
if not db.is_file():
    raise SystemExit(f"Database backup source not found: {db}")

monitor_file = ROOT / "app" / "services" / "discovery_monitor.py"
if monitor_file.exists():
    raise SystemExit(
        f"{monitor_file} already exists. No files were changed; inspect it first."
    )

# Validate every expected source section before creating backups or editing.
main = (ROOT / "app" / "main.py").read_text(encoding="utf-8")
discovery = (ROOT / "app" / "api" / "routes" / "discovery.py").read_text(encoding="utf-8")
registry = (ROOT / "app" / "services" / "device_registry.py").read_text(encoding="utf-8")

checks = [
    ("main lifespan", "@asynccontextmanager\nasync def lifespan(app: FastAPI):" in main),
    ("discovery scan endpoint", "@router.post(\"/scan\")\nasync def scan_local_network(" in discovery),
    ("discovery commit point", "        db.commit()\n\n        return {" in discovery),
    ("registry reconciliation", "        timestamp = device.last_positive_seen_at\n\n        if timestamp is None:" in registry),
    ("registry observation import", "from app.models import Device, DeviceInterface, DeviceObservation, Network" in registry),
]

failed = [name for name, ok in checks if not ok]
if failed:
    raise SystemExit(
        "Source validation failed; no files changed: " + ", ".join(failed)
    )

# Back up the database and all source files being modified.
backup_dir = ROOT / "backups" / f"before_icmp_monitor_{stamp}"
backup_dir.mkdir(parents=True, exist_ok=False)

shutil.copy2(db, backup_dir / "twinguard.db")
for path in files:
    relative = path.relative_to(ROOT)
    target = backup_dir / relative
    target.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(path, target)

print(f"Backups created: {backup_dir}")

# 1. Device registry: persistently evaluate the last three probe events.
registry = registry.replace(
    "def reconcile_device_statuses(db: Session, network_id=None,now=None):",
    """def has_three_consecutive_icmp_misses(db: Session, device_id: str) -> bool:
    events = (
        db.query(DeviceObservation.source)
        .filter(
            DeviceObservation.device_id == device_id,
            DeviceObservation.source.in_(
                ("icmp_miss", "icmp", "icmp_arp")
            ),
        )
        .order_by(
            DeviceObservation.observed_at.desc(),
            DeviceObservation.id.desc(),
        )
        .limit(3)
        .all()
    )

    return (
        len(events) == 3
        and all(event[0] == "icmp_miss" for event in events)
    )


def reconcile_device_statuses(db: Session, network_id=None, now=None):""",
    1,
)

old_status_block = """        timestamp = device.last_positive_seen_at

        if timestamp is None:
            expected_status = "unknown"
        else:
            positive_time = as_utc(timestamp)

            if positive_time > current:
                expected_status = "unknown"
            elif positive_time >= cutoff:
                expected_status = "active"
            else:
                expected_status = "cached"
"""

new_status_block = """        timestamp = device.last_positive_seen_at

        if timestamp is None:
            expected_status = "unknown"
        elif has_three_consecutive_icmp_misses(db, device.id):
            expected_status = "cached"
        else:
            positive_time = as_utc(timestamp)

            if positive_time > current:
                expected_status = "unknown"
            elif positive_time >= cutoff:
                expected_status = "active"
            else:
                expected_status = "cached"
"""

if registry.count(old_status_block) != 1:
    raise SystemExit("Could not uniquely locate the registry status block.")

registry = registry.replace(old_status_block, new_status_block, 1)

# 2. Discovery route: imports and a shared lock for manual + automatic scans.
discovery = discovery.replace(
    "import ipaddress\nimport time\n",
    "import asyncio\nimport ipaddress\nimport json\nimport time\nfrom datetime import datetime, timezone\n",
    1,
)

discovery = discovery.replace(
    "from sqlalchemy.orm import Session",
    "from sqlalchemy.orm import Session, selectinload",
    1,
)

discovery = discovery.replace(
    "from app.models import Network, NetworkInterface",
    "from app.models import Device, DeviceObservation, Network, NetworkInterface",
    1,
)

discovery = discovery.replace(
    "from app.services.device_registry import register_device_observation",
    """from app.services.device_registry import (
    has_three_consecutive_icmp_misses,
    register_device_observation,
)""",
    1,
)

discovery = discovery.replace(
    "router = APIRouter(\n",
    "SCAN_LOCK = asyncio.Lock()\n\n\nrouter = APIRouter(\n",
    1,
)

# Move the existing scan implementation behind a lock-protected endpoint.
old_endpoint = """@router.post("/scan")
async def scan_local_network(
    payload: ScanRequest,
    db: Session = Depends(get_db),
):"""

new_endpoint = """async def _scan_local_network(
    payload: ScanRequest,
    db: Session,
):"""

if discovery.count(old_endpoint) != 1:
    raise SystemExit("Could not uniquely locate the scan endpoint.")

discovery = discovery.replace(old_endpoint, new_endpoint, 1)

# Add one persistent miss observation per previously reachable device per scan.
old_commit = """        db.commit()

        return {
            "status": "completed","""

new_commit = """        # Record one missed probe per previously reachable device.
        # Multiple interfaces/IPs belonging to one device count as one miss.
        responsive_set = set(responsive_ips)

        tracked_devices = (
            db.query(Device)
            .options(selectinload(Device.interfaces))
            .filter(
                Device.network_id == network_record.id,
                Device.last_positive_seen_at.isnot(None),
            )
            .all()
        )

        miss_time = datetime.now(timezone.utc)
        cached_by_misses = 0

        for device in tracked_devices:
            known_ips = set()

            for interface in device.interfaces:
                if not interface.ip_address:
                    continue

                try:
                    address = ipaddress.ip_address(interface.ip_address)
                except ValueError:
                    continue

                if address.version == 4 and address in subnet:
                    ip_text = str(address)
                    if ip_text != candidate.ip_address:
                        known_ips.add(ip_text)

            if not known_ips:
                continue

            # Any responding known address means this device was reachable.
            if known_ips.intersection(responsive_set):
                continue

            db.add(
                DeviceObservation(
                    device_id=device.id,
                    source="icmp_miss",
                    confidence=70,
                    details=json.dumps({
                        "reason": "no_icmp_echo_response",
                        "probe": "single_icmp_echo",
                        "scanned_ips": sorted(known_ips),
                        "subnet": candidate.cidr,
                    }),
                    observed_at=miss_time,
                )
            )
            db.flush()

            if has_three_consecutive_icmp_misses(db, device.id):
                if device.status != "cached":
                    device.status = "cached"
                    device.updated_at = miss_time
                    cached_by_misses += 1

        db.commit()

        return {
            "status": "completed","""

if discovery.count(old_commit) != 1:
    raise SystemExit("Could not uniquely locate the discovery commit point.")

discovery = discovery.replace(old_commit, new_commit, 1)

# Add useful scan output without removing existing response fields.
old_response = '''            "icmp_responses": len(responsive_ips),
            "new_devices": new_count,'''
new_response = '''            "icmp_responses": len(responsive_ips),
            "devices_marked_cached_by_misses": cached_by_misses,
            "new_devices": new_count,'''

if discovery.count(old_response) != 1:
    raise SystemExit("Could not uniquely locate the scan response fields.")

discovery = discovery.replace(old_response, new_response, 1)

# Add the lock-protected public endpoint before connection-check.
connection_marker = '@router.post("/connection-check")'
wrapper = '''@router.post("/scan")
async def scan_local_network(
    payload: ScanRequest,
    db: Session = Depends(get_db),
):
    async with SCAN_LOCK:
        return await _scan_local_network(payload, db)


'''

if discovery.count(connection_marker) != 1:
    raise SystemExit("Could not locate the connection-check endpoint.")

discovery = discovery.replace(
    connection_marker,
    wrapper + connection_marker,
    1,
)

# 3. Background monitor: one sequential cycle, no overlapping scans.
monitor_source = '''import asyncio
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
                        scan_local_network,
                    )

                    result = await scan_local_network(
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
'''

# 4. Application lifespan starts and cleanly stops the monitor task.
main = main.replace(
    "import logging\n",
    "import asyncio\nimport logging\n",
    1,
)

main = main.replace(
    "from app.core.config import get_settings\n",
    "from app.core.config import get_settings\nfrom app.services.discovery_monitor import discovery_monitor_loop\n",
    1,
)

old_lifespan = '''    logger.info(
        "%s starting in %s mode",
        settings.app_name,
        settings.app_env,
    )
    yield
    logger.info("%s shutting down", settings.app_name)
'''

new_lifespan = '''    logger.info(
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
'''

if main.count(old_lifespan) != 1:
    raise SystemExit("Could not uniquely locate the application lifespan.")

main = main.replace(old_lifespan, new_lifespan, 1)

# Write source only after all transformations have succeeded in memory.
(ROOT / "app" / "services" / "device_registry.py").write_text(
    registry, encoding="utf-8"
)
(ROOT / "app" / "api" / "routes" / "discovery.py").write_text(
    discovery, encoding="utf-8"
)
monitor_file.write_text(monitor_source, encoding="utf-8")
(ROOT / "app" / "main.py").write_text(main, encoding="utf-8")

print("Patch applied.")
print("Changed: device_registry.py, discovery.py, main.py")
print("Created: app/services/discovery_monitor.py")
print(f"Backup folder: {backup_dir}")
