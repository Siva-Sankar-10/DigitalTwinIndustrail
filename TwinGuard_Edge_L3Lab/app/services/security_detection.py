"""Conservative, explainable endpoint behavior detections.

These rules identify suspicious behavior for investigation. They do not prove
that a process is malware or that it caused an infection.
"""

from __future__ import annotations

import ipaddress
import posixpath
from typing import Any


WINDOWS_SUSPICIOUS_PREFIXES = (
    "\\appdata\\local\\temp\\",
    "\\windows\\temp\\",
)
UNIX_SUSPICIOUS_PREFIXES = (
    "/tmp/",
    "/var/tmp/",
    "/dev/shm/",
)


def _is_writable_temp_path(path: str | None) -> bool:
    if not path:
        return False
    normalized = path.replace("/", "\\").lower()
    if any(prefix in normalized for prefix in WINDOWS_SUSPICIOUS_PREFIXES):
        return True
    unix_path = posixpath.normpath(path).lower()
    return any(unix_path.startswith(prefix) for prefix in UNIX_SUSPICIOUS_PREFIXES)


def _is_public_ip(value: str | None) -> bool:
    if not value:
        return False
    try:
        address = ipaddress.ip_address(value)
    except ValueError:
        return False
    return address.is_global


def detect_snapshot_findings(
    *,
    agent: Any,
    snapshot: Any,
    device: Any | None,
) -> list[dict[str, Any]]:
    """Return only findings backed by a multi-signal rule in latest telemetry."""
    if device is None or not isinstance(snapshot.payload, dict):
        return []

    payload = snapshot.payload
    processes = payload.get("processes") or []
    connections = payload.get("connections") or []
    processes_by_pid = {
        item.get("pid"): item
        for item in processes
        if isinstance(item, dict) and isinstance(item.get("pid"), int)
    }

    results: list[dict[str, Any]] = []
    seen: set[tuple[int, str, int]] = set()

    for connection in connections:
        if not isinstance(connection, dict):
            continue
        pid = connection.get("pid")
        remote = connection.get("remote_address") or {}
        remote_ip = remote.get("ip") if isinstance(remote, dict) else None
        remote_port = remote.get("port") if isinstance(remote, dict) else None

        if (
            not isinstance(pid, int)
            or connection.get("protocol") != "tcp"
            or str(connection.get("status", "")).upper() != "ESTABLISHED"
            or not _is_public_ip(remote_ip)
        ):
            continue

        process = processes_by_pid.get(pid)
        if not process or not _is_writable_temp_path(process.get("executable_path")):
            continue

        digest = process.get("executable_sha256")
        if not isinstance(digest, str) or len(digest) != 64:
            continue

        key = (pid, remote_ip, int(remote_port or 0))
        if key in seen:
            continue
        seen.add(key)

        interfaces = getattr(device, "interfaces", []) or []
        ip_addresses = sorted({
            item.ip_address for item in interfaces if getattr(item, "ip_address", None)
        })
        network = getattr(device, "network", None)

        results.append({
            "finding_id": f"{agent.id}:{pid}:{remote_ip}:{remote_port}",
            "title": "Suspicious process-to-internet activity",
            "category": "suspicious_execution_and_network_activity",
            "severity": "medium",
            "confidence": "moderate",
            "status": "needs_investigation",
            "malware_confirmed": False,
            "device": {
                "id": device.id,
                "hostname": device.hostname or agent.hostname,
                "ip_addresses": ip_addresses,
                "network_id": device.network_id,
                "network_name": getattr(network, "name", None),
                "device_status": device.status,
            },
            "endpoint": {
                "agent_id": agent.id,
                "operating_system": agent.operating_system,
                "last_seen_at": agent.last_seen_at.isoformat() if agent.last_seen_at else None,
            },
            "process": {
                "pid": pid,
                "name": process.get("name"),
                "executable_path": process.get("executable_path"),
                "sha256": digest.lower(),
            },
            "remote_connection": {
                "ip": remote_ip,
                "port": remote_port,
                "protocol": "tcp",
                "state": "ESTABLISHED",
            },
            "observed_at": snapshot.collected_at.isoformat(),
            "evidence": [
                "The executable is running from a user-writable temporary directory.",
                "The same process ID has an established TCP connection to a public IP address.",
                "A SHA-256 hash was collected for the executable.",
            ],
            "recommended_action": (
                "Verify the executable, inspect its hash with a trusted reputation source, "
                "and investigate the remote destination before taking containment action."
            ),
            "process_attribution": "associated_process_not_proven_entry_cause",
        })

    return results
