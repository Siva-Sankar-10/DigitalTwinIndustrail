import asyncio
import ipaddress

from app.services import network_discovery


def test_ping_sweep_scans_large_subnet_with_bounded_concurrency(monkeypatch):
    active = 0
    peak_active = 0
    probed = 0

    async def fake_ping(_ip):
        nonlocal active, peak_active, probed
        active += 1
        probed += 1
        peak_active = max(peak_active, active)
        await asyncio.sleep(0)
        active -= 1
        return False

    monkeypatch.setattr(network_discovery, "_ping_host", fake_ping)

    result = asyncio.run(
        network_discovery.ping_sweep(
            ipaddress.ip_network("192.168.16.0/20"),
            "192.168.16.1",
        )
    )

    assert result == []
    assert probed == 4093
    assert peak_active <= network_discovery.MAX_CONCURRENT_PINGS
    assert network_discovery.MAX_DISCOVERY_HOSTS == 4094


def test_ping_sweep_returns_responsive_addresses_in_numeric_order(monkeypatch):
    async def fake_ping(ip):
        return ip in {"192.168.1.10", "192.168.1.2"}

    monkeypatch.setattr(network_discovery, "_ping_host", fake_ping)
    result = asyncio.run(
        network_discovery.ping_sweep(
            ipaddress.ip_network("192.168.1.0/28"),
            "192.168.1.1",
        )
    )

    assert result == ["192.168.1.2", "192.168.1.10"]


def test_interface_link_state_uses_os_reported_status(monkeypatch):
    class Stats:
        def __init__(self, isup):
            self.isup = isup

    monkeypatch.setattr(
        network_discovery.psutil,
        "net_if_stats",
        lambda: {"Ethernet": Stats(False), "Wi-Fi": Stats(True)},
    )

    assert network_discovery.get_interface_link_state("Ethernet") == "down"
    assert network_discovery.get_interface_link_state("Wi-Fi") == "up"
    assert network_discovery.get_interface_link_state("Missing") == "unknown"
