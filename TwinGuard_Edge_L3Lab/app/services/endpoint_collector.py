import hashlib
import os
import platform
import socket
import re
from collections import OrderedDict
from datetime import datetime, timezone
from pathlib import Path

import psutil


AGENT_VERSION = "0.2.0"

DEFAULT_PROCESS_LIMIT = 200
DEFAULT_CONNECTION_LIMIT = 500
DEFAULT_HASH_LIMIT = 20
DEFAULT_MAX_FILE_BYTES = 50 * 1024 * 1024

_HASH_CACHE = OrderedDict()
_HASH_CACHE_LIMIT = 512


def _serialize_address(address):
    if not address:
        return None

    if hasattr(address, "ip"):
        return {
            "ip": address.ip,
            "port": address.port,
        }

    if isinstance(address, tuple) and len(address) >= 2:
        return {
            "ip": str(address[0]),
            "port": int(address[1]),
        }

    return None


def _hash_executable(path, max_file_bytes=DEFAULT_MAX_FILE_BYTES,
                     allow_new_hash=True):
    if not path:
        return None, "unavailable"

    try:
        file_path = Path(path)
        stat = file_path.stat()

        if not file_path.is_file():
            return None, "not_a_file"

        if stat.st_size > max_file_bytes:
            return None, "skipped_size"

        cache_key = (
            str(file_path.resolve()).lower(),
            stat.st_size,
            stat.st_mtime_ns,
        )

        cached = _HASH_CACHE.get(cache_key)
        if cached:
            _HASH_CACHE.move_to_end(cache_key)
            return cached, "cached"

        if not allow_new_hash:
            return None, "cycle_limit"

        digest = hashlib.sha256()
        total_read = 0

        with file_path.open("rb") as file:
            while True:
                chunk = file.read(1024 * 1024)

                if not chunk:
                    break

                total_read += len(chunk)

                if total_read > max_file_bytes:
                    return None, "skipped_size"

                digest.update(chunk)

        result = digest.hexdigest()
        _HASH_CACHE[cache_key] = result
        _HASH_CACHE.move_to_end(cache_key)

        while len(_HASH_CACHE) > _HASH_CACHE_LIMIT:
            _HASH_CACHE.popitem(last=False)

        return result, "hashed"

    except (OSError, PermissionError):
        return None, "inaccessible"


_VIRTUAL_INTERFACE_PATTERNS = {
    "loopback": ("loopback",),
    "hyper-v": ("hyper-v", "vmswitch", "vethernet"),
    "vmware": ("vmware", "vmnet"),
    "virtualbox": ("virtualbox", "vbox"),
    "docker": ("docker", "br-", "docker0"),
    "wsl": ("wsl",),
    "vpn_or_tunnel": ("tun", "tap", "tailscale", "wireguard", "zerotier", "utun", "ppp"),
    "bridge_or_veth": ("bridge", "veth", "virbr"),
}


def _classify_virtual_interface(name):
    normalized = str(name or "").lower()
    for category, markers in _VIRTUAL_INTERFACE_PATTERNS.items():
        if any(marker in normalized for marker in markers):
            return category
    return None


def _collect_network_interfaces():
    results = []
    addresses = psutil.net_if_addrs()
    stats = psutil.net_if_stats()
    for name, entries in addresses.items():
        # Hyper-V vEthernet adapters are intentionally excluded from TwinGuard
        # endpoint inventory. Physical Wi-Fi/Ethernet adapters are retained.
        normalized_name = str(name or "").casefold()
        if any(marker in normalized_name for marker in (
            "vethernet", "hyper-v", "hyperv", "default switch", "vmswitch",
        )):
            continue
        stat = stats.get(name)
        virtual_type = _classify_virtual_interface(name)
        serialized = []
        for entry in entries[:20]:
            family = getattr(entry.family, "name", str(entry.family))
            serialized.append({
                "family": family,
                "address": str(entry.address),
                "netmask": str(entry.netmask) if entry.netmask else None,
            })
        results.append({
            "name": str(name)[:255],
            "is_up": bool(stat.isup) if stat else False,
            "mtu": int(stat.mtu) if stat and stat.mtu else None,
            "speed_mbps": int(stat.speed) if stat and stat.speed > 0 else None,
            "is_virtual": virtual_type is not None,
            "virtual_type": virtual_type,
            "addresses": serialized,
        })
    return results[:100]


def _collect_listening_ports(process_names):
    results = []
    try:
        for item in psutil.net_connections(kind="inet"):
            is_tcp_listener = (
                item.type == socket.SOCK_STREAM
                and str(item.status).upper() == "LISTEN"
                and item.laddr
            )
            is_udp_bound = item.type == socket.SOCK_DGRAM and item.laddr
            if not (is_tcp_listener or is_udp_bound):
                continue
            address = _serialize_address(item.laddr)
            if not address:
                continue
            results.append({
                "pid": item.pid,
                "process_name": process_names.get(item.pid),
                "protocol": "tcp" if item.type == socket.SOCK_STREAM else "udp",
                "local_address": address,
                "state": "LISTEN" if is_tcp_listener else "BOUND",
            })
            if len(results) >= 1000:
                break
    except (psutil.Error, OSError, NotImplementedError):
        pass
    return results


def collect_endpoint_snapshot(
    process_limit=DEFAULT_PROCESS_LIMIT,
    connection_limit=DEFAULT_CONNECTION_LIMIT,
    hash_limit=DEFAULT_HASH_LIMIT,
    max_file_bytes=DEFAULT_MAX_FILE_BYTES,
):
    process_limit = max(1, min(int(process_limit), 1000))
    connection_limit = max(1, min(int(connection_limit), 2000))
    hash_limit = max(0, min(int(hash_limit), 100))
    max_file_bytes = max(1024, min(int(max_file_bytes), 100 * 1024 * 1024))

    errors = []
    processes = []
    connections = []
    hashes_created = 0
    processes_truncated = False
    connections_truncated = False
    process_names = {}

    try:
        iterator = psutil.process_iter(
            attrs=["pid", "name", "ppid", "exe"]
        )

        for process in iterator:
            if len(processes) >= process_limit:
                processes_truncated = True
                break

            try:
                info = process.info or {}
                executable = info.get("exe")

                allow_hash = hashes_created < hash_limit
                file_hash, hash_status = _hash_executable(
                    executable,
                    max_file_bytes=max_file_bytes,
                    allow_new_hash=allow_hash,
                )

                if hash_status == "hashed":
                    hashes_created += 1

                process_pid = info.get("pid")
                if process_pid is not None:
                    process_names[process_pid] = info.get("name")

                processes.append({
                    "pid": process_pid,
                    "name": info.get("name"),
                    "parent_pid": info.get("ppid"),
                    "executable_path": executable,
                    "executable_sha256": file_hash,
                    "hash_status": hash_status,
                })

            except (
                psutil.NoSuchProcess,
                psutil.AccessDenied,
                psutil.ZombieProcess,
                OSError,
            ) as exc:
                if len(errors) < 20:
                    errors.append({
                        "component": "process",
                        "error": type(exc).__name__,
                    })

    except (psutil.Error, OSError, NotImplementedError) as exc:
        errors.append({
            "component": "process_inventory",
            "error": type(exc).__name__,
        })

    try:
        raw_connections = psutil.net_connections(kind="inet")

        for connection in raw_connections:
            if len(connections) >= connection_limit:
                connections_truncated = True
                break

            connections.append({
                "pid": connection.pid,
                "protocol": (
                    "tcp" if connection.type == socket.SOCK_STREAM
                    else "udp"
                ),
                "local_address": _serialize_address(connection.laddr),
                "remote_address": _serialize_address(connection.raddr),
                "status": connection.status,
            })

    except (psutil.Error, OSError, NotImplementedError) as exc:
        errors.append({
            "component": "network_connections",
            "error": type(exc).__name__,
        })

    try:
        cpu_percent = psutil.cpu_percent(interval=None)
        memory = psutil.virtual_memory()

        system_drive = os.environ.get("SystemDrive", "C:")
        disk_path = (
            system_drive + "\\"
            if os.name == "nt"
            else "/"
        )
        disk = psutil.disk_usage(disk_path)

        resources = {
            "cpu_percent": cpu_percent,
            "memory_percent": memory.percent,
            "memory_total_bytes": memory.total,
            "memory_available_bytes": memory.available,
            "disk_percent": disk.percent,
            "disk_total_bytes": disk.total,
            "disk_used_bytes": disk.used,
            "disk_free_bytes": disk.free,
        }

    except (psutil.Error, OSError, PermissionError) as exc:
        resources = {}
        errors.append({
            "component": "system_resources",
            "error": type(exc).__name__,
        })

    network_interfaces = _collect_network_interfaces()
    listening_ports = _collect_listening_ports(process_names)

    return {
        "agent_version": AGENT_VERSION,
        "collected_at": datetime.now(timezone.utc).isoformat(),
        "host": {
            "hostname": socket.gethostname(),
            "operating_system": platform.system(),
            "os_release": platform.release(),
            "architecture": platform.machine(),
            "python_version": platform.python_version(),
        },
        "resources": resources,
        "processes": processes,
        "connections": connections,
        "network_interfaces": network_interfaces,
        "listening_ports": listening_ports,
        "collection_summary": {
            "process_count": len(processes),
            "connection_count": len(connections),
            "new_hashes_created": hashes_created,
            "processes_truncated": processes_truncated,
            "connections_truncated": connections_truncated,
            "errors": errors,
        },
    }
