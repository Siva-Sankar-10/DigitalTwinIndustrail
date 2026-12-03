import asyncio
import ipaddress
import os
import re
import socket
import subprocess

from dataclasses import dataclass

import psutil

from app.services.device_identity import normalize_mac_address


# A /20 contains 4,094 usable IPv4 host addresses. Larger subnets are
# deliberately excluded from automatic discovery to keep scans bounded.
MAX_DISCOVERY_HOSTS = 4094
MAX_CONCURRENT_PINGS = 64
PING_BATCH_SIZE = 256
PING_PROCESS_TIMEOUT_SECONDS = 2.5


def is_excluded_hyperv_interface(name: str) -> bool:
    """Hide Hyper-V virtual Ethernet adapters from LAN discovery.

    Physical Wi-Fi and Ethernet adapters remain eligible. This is a display /
    discovery exclusion only; it never disables or changes a Windows adapter.
    """
    normalized = str(name or "").casefold()
    return any(marker in normalized for marker in (
        "vethernet", "hyper-v", "hyperv", "default switch", "vmswitch",
    ))


def get_wifi_ssids() -> dict[str, str]:
    if os.name != "nt":
        return {}

    # Keep the command static and execute without shell=True. No interface or
    # user-provided string is ever interpolated into the command line.
    command = "chcp 65001>nul & netsh wlan show interfaces"

    try:
        result = subprocess.run(
            ["cmd.exe", "/d", "/s", "/c", command],
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=8,
            check=False,
        )
    except (OSError, subprocess.TimeoutExpired):
        return {}

    if result.returncode != 0:
        return {}

    ssids = {}

    # Parse each interface block separately.
    blocks = re.split(
        r"(?im)^\s*Name\s*:\s*",
        result.stdout,
    )

    for block in blocks[1:]:
        lines = block.splitlines()

        if not lines:
            continue

        interface_name = lines[0].strip()

        if not interface_name:
            continue

        # Match SSID exactly, never BSSID.
        match = re.search(
            r"(?im)^\s*SSID\s*:\s*(.*?)\s*$",
            block,
        )

        if match is None:
            continue

        ssid = match.group(1).strip()

        if ssid and ssid not in ("0", "<not connected>"):
            ssids[interface_name.casefold()] = ssid

    return ssids


@dataclass(frozen=True)
class LocalNetworkCandidate:
    interface_name: str
    ip_address: str
    netmask: str
    cidr: str
    mac_address: str | None
    is_up: bool
    host_count: int
    scan_eligible: bool
    ssid: str | None = None

    @property
    def identity_key(self) -> str:
        """Identity for a remembered LAN; SSID is preferred over adapter name."""
        if self.ssid and self.ssid.strip():
            return f"wifi|{self.ssid.strip().casefold()}|{self.cidr}"
        if self.mac_address:
            return f"ethernet|{self.cidr}|{self.mac_address.casefold()}"
        return f"subnet|{self.cidr}"
def get_local_networks() -> list[LocalNetworkCandidate]:
    interfaces = psutil.net_if_addrs()
    statistics = psutil.net_if_stats()
    wifi_ssids = get_wifi_ssids()

    candidates = []

    for interface_name, addresses in interfaces.items():
        if is_excluded_hyperv_interface(interface_name):
            continue
        stats = statistics.get(interface_name)

        if stats is None or not stats.isup:
            continue

        ipv4_entry = next(
            (
                item for item in addresses
                if item.family == socket.AF_INET
                and item.address
                and item.netmask
            ),
            None,
        )

        if ipv4_entry is None:
            continue

        try:
            address = ipaddress.IPv4Address(ipv4_entry.address)

            if (
                address.is_loopback
                or address.is_link_local
                or not address.is_private
            ):
                continue

            network = ipaddress.ip_network(
                f"{ipv4_entry.address}/{ipv4_entry.netmask}",
                strict=False,
            )

        except ValueError:
            continue

        if not network.is_private:
            continue

        if network.prefixlen < 31:
            host_count = network.num_addresses - 2
        else:
            host_count = network.num_addresses

        mac_address = None

        for item in addresses:
            if item.family == psutil.AF_LINK and item.address:
                mac_address = normalize_mac_address(item.address)
                if mac_address:
                    break
                

        candidates.append(
            LocalNetworkCandidate(
                interface_name=interface_name,
                ssid=wifi_ssids.get(interface_name.casefold()),
                ip_address=address.compressed,
                netmask=ipv4_entry.netmask,
                cidr=str(network),
                mac_address=mac_address,
                is_up=True,
                host_count=host_count,
                scan_eligible=(
                    host_count > 0
                    and host_count <= MAX_DISCOVERY_HOSTS
                    and (
                        not interface_name.casefold().startswith(
                            ("wi-fi", "wifi", "wlan", "wireless")
                        )
                        or bool(wifi_ssids.get(interface_name.casefold()))
                    )
                ),
            )
        )

    return candidates


async def _ping_host(ip_address: str) -> bool:
    if os.name == "nt":
        arguments = ["-n", "1", "-w", "700", ip_address]
    else:
        arguments = ["-c", "1", "-W", "1", ip_address]

    process = None
    try:
        process = await asyncio.create_subprocess_exec(
            "ping",
            *arguments,
            stdout=asyncio.subprocess.PIPE,
            stderr=asyncio.subprocess.STDOUT,
        )

        output, _ = await asyncio.wait_for(
            process.communicate(),
            timeout=PING_PROCESS_TIMEOUT_SECONDS,
        )

        text = output.decode(errors="replace").lower()
        if os.name == "nt":
            return bool(re.search(r"ttl\s*=\s*\d+", text))
        return "bytes from" in text

    except asyncio.CancelledError:
        if process is not None and process.returncode is None:
            process.kill()
            await process.wait()
        raise
    except (OSError, asyncio.TimeoutError):
        if process is not None and process.returncode is None:
            process.kill()
            await process.wait()
        return False


async def ping_sweep(
    network: ipaddress.IPv4Network,
    local_ip: str,
) -> list[str]:
    """Probe a private subnet using bounded batches and bounded concurrency.

    Only one batch of at most PING_BATCH_SIZE tasks is allocated at a time;
    this avoids creating thousands of pending asyncio tasks for a /20 scan.
    """
    semaphore = asyncio.Semaphore(MAX_CONCURRENT_PINGS)
    responsive: list[str] = []
    batch: list[str] = []

    async def probe(address: str) -> str | None:
        async with semaphore:
            return address if await _ping_host(address) else None

    async def scan_batch(addresses: list[str]) -> None:
        results = await asyncio.gather(*(probe(address) for address in addresses))
        responsive.extend(address for address in results if address is not None)

    for address in network.hosts():
        address_text = str(address)
        if address_text == local_ip:
            continue
        batch.append(address_text)
        if len(batch) >= PING_BATCH_SIZE:
            await scan_batch(batch)
            batch = []

    if batch:
        await scan_batch(batch)

    return sorted(responsive, key=lambda value: int(ipaddress.IPv4Address(value)))


def get_interface_link_state(interface_name: str) -> str:
    """Return OS-reported interface state; this is not definitive cable proof."""
    try:
        stats = psutil.net_if_stats().get(interface_name)
    except (OSError, RuntimeError):
        return "unknown"
    if stats is None:
        return "unknown"
    return "up" if stats.isup else "down"


async def read_arp_table(
    network: ipaddress.IPv4Network,
) -> dict[str, str]:

    if os.name == "nt":
        arguments = ["arp", "-a"]
    else:
        arguments = ["ip", "neigh", "show"]

    try:
        process = await asyncio.create_subprocess_exec(
            *arguments,
            stdout=asyncio.subprocess.PIPE,
            stderr=asyncio.subprocess.PIPE,
        )

        stdout, _ = await asyncio.wait_for(
            process.communicate(),
            timeout=5,
        )

    except (OSError, asyncio.TimeoutError):
        return {}

    output = stdout.decode(errors="replace")

    pattern = re.compile(
        r"^\s*(\d{1,3}(?:\.\d{1,3}){3})\s+"
        r"([0-9a-fA-F]{2}(?:[-:][0-9a-fA-F]{2}){5})"
        r"\s+dynamic\b",
        re.MULTILINE | re.IGNORECASE,
    )

    neighbors = {}

    for match in pattern.finditer(output):
        ip_address = match.group(1)
        mac_address = normalize_mac_address(match.group(2))

        try:
            address = ipaddress.ip_address(ip_address)
        except ValueError:
            continue

        if (
            address in network
            and mac_address is not None
        ):
            neighbors[ip_address] = mac_address

    return neighbors


def get_hostname() -> str:
    return socket.gethostname()

