"""Read-only host network throughput sampling for the monitoring dashboard."""

from __future__ import annotations

import ipaddress
import socket
import threading
import time
from datetime import datetime, timezone

import psutil
from fastapi import APIRouter, Depends
from sqlalchemy.orm import Session

from app.db.session import get_db
from app.models.operations import NetworkBandwidthSample
from app.services.network_discovery import is_excluded_hyperv_interface

router = APIRouter(prefix="/api/v1/monitoring", tags=["Network Monitoring"])
_SAMPLE_LOCK = threading.Lock()
_PREVIOUS: dict[str, tuple[float, int, int]] = {}
_LAST_DB_WRITE_MONO = 0.0
PERSIST_INTERVAL_SECONDS = 5.0
MAX_HISTORY_SAMPLES = 150


def _default_route_ip() -> str | None:
    """Resolve the OS-selected IPv4 source address without sending a packet."""
    probe = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        probe.connect(("192.0.2.1", 80))  # TEST-NET; UDP connect sends no payload.
        return probe.getsockname()[0]
    except OSError:
        return None
    finally:
        probe.close()


@router.get("/bandwidth")
def get_bandwidth_sample(db: Session = Depends(get_db)):
    global _LAST_DB_WRITE_MONO

    source_ip = _default_route_ip()
    interface_addresses = psutil.net_if_addrs()
    interface_stats = psutil.net_if_stats()
    counters = psutil.net_io_counters(pernic=True) or {}
    selected = None
    fallback = None

    for interface_name, entries in interface_addresses.items():
        if is_excluded_hyperv_interface(interface_name):
            continue
        stats = interface_stats.get(interface_name)
        if stats is None or not stats.isup or interface_name not in counters:
            continue
        ipv4 = next((entry for entry in entries if entry.family == socket.AF_INET and entry.address and entry.netmask), None)
        if ipv4 is None:
            continue
        try:
            address = ipaddress.IPv4Address(ipv4.address)
            if address.is_loopback or address.is_link_local or not address.is_private:
                continue
            subnet = ipaddress.ip_network(f"{ipv4.address}/{ipv4.netmask}", strict=False)
        except ValueError:
            continue
        candidate = (interface_name, address.compressed, str(subnet))
        if fallback is None:
            fallback = candidate
        if source_ip and address.compressed == source_ip:
            selected = candidate
            break

    selected = selected or fallback
    if selected is None:
        return {
            "available": False,
            "sample_ready": False,
            "message": "No eligible physical private-network interface is currently connected.",
            "sampled_at": datetime.now(timezone.utc).isoformat(),
            "history": [],
        }

    interface_name, local_ip, cidr = selected
    current = counters[interface_name]
    now_mono = time.monotonic()
    rx = int(current.bytes_recv)
    tx = int(current.bytes_sent)

    with _SAMPLE_LOCK:
        previous = _PREVIOUS.get(interface_name)
        _PREVIOUS[interface_name] = (now_mono, rx, tx)

    download_mbps = 0.0
    upload_mbps = 0.0
    sample_ready = previous is not None
    interval_seconds = None
    if previous is not None:
        old_time, old_rx, old_tx = previous
        elapsed = now_mono - old_time
        if elapsed > 0 and rx >= old_rx and tx >= old_tx:
            interval_seconds = round(elapsed, 3)
            download_mbps = round(((rx - old_rx) * 8) / elapsed / 1_000_000, 3)
            upload_mbps = round(((tx - old_tx) * 8) / elapsed / 1_000_000, 3)
        else:
            sample_ready = False

    if sample_ready:
        should_persist = False
        with _SAMPLE_LOCK:
            if now_mono - _LAST_DB_WRITE_MONO >= PERSIST_INTERVAL_SECONDS:
                _LAST_DB_WRITE_MONO = now_mono
                should_persist = True
        if should_persist:
            db.add(NetworkBandwidthSample(
                interface_name=interface_name,
                local_ip=local_ip,
                download_mbps=download_mbps,
                upload_mbps=upload_mbps,
                sampled_at=datetime.now(timezone.utc),
            ))
            db.commit()
            # Retain only the newest 10,000 samples per interface.
            stale_ids = [row[0] for row in db.query(NetworkBandwidthSample.id)
                .filter(NetworkBandwidthSample.interface_name == interface_name)
                .order_by(NetworkBandwidthSample.sampled_at.desc())
                .offset(10_000).all()]
            if stale_ids:
                db.query(NetworkBandwidthSample).filter(NetworkBandwidthSample.id.in_(stale_ids)).delete(synchronize_session=False)
                db.commit()

    rows = (
        db.query(NetworkBandwidthSample)
        .filter(NetworkBandwidthSample.interface_name == interface_name)
        .order_by(NetworkBandwidthSample.sampled_at.desc())
        .limit(MAX_HISTORY_SAMPLES)
        .all()
    )
    history = [{
        "sampled_at": row.sampled_at.isoformat(),
        "download_mbps": row.download_mbps,
        "upload_mbps": row.upload_mbps,
    } for row in reversed(rows)]

    return {
        "available": True,
        "sample_ready": sample_ready,
        "interface_name": interface_name,
        "local_ip": local_ip,
        "cidr": cidr,
        "download_mbps": download_mbps,
        "upload_mbps": upload_mbps,
        "interval_seconds": interval_seconds,
        "sampled_at": datetime.now(timezone.utc).isoformat(),
        "measurement": "interface_throughput",
        "note": "Rates are measured from operating-system interface byte counters. This is actual interface throughput, not an ISP speed-test result. History is stored locally by TwinGuard.",
        "history": history,
    }
