import pytest

from fastapi.testclient import TestClient
from sqlalchemy import create_engine, event
from sqlalchemy.orm import sessionmaker
from sqlalchemy.pool import StaticPool

from app.db.base import Base
from app.db.session import get_db
from app.main import app

from app.services.network_discovery import LocalNetworkCandidate
from app.api.routes import discovery


@pytest.fixture
def discovery_client():
    
    engine = create_engine(
        "sqlite://",
        connect_args={"check_same_thread": False},
        poolclass=StaticPool,
    )

    @event.listens_for(engine, "connect")
    def enable_foreign_keys(connection, record):
        cursor = connection.cursor()
        cursor.execute("PRAGMA foreign_keys=ON")
        cursor.close()

    Base.metadata.create_all(engine)

    TestSession = sessionmaker(
        bind=engine,
        autoflush=False,
        expire_on_commit=False,
    )

    def override_get_db():
        db = TestSession()
        try:
            yield db
        finally:
            db.close()

    previous = app.dependency_overrides.copy()
    app.dependency_overrides[get_db] = override_get_db

    try:
        with TestClient(
    app,
    headers={"Tailscale-User-Login": "twinguard-test@example.invalid"},
) as client:
            yield client
    finally:
        app.dependency_overrides.clear()
        app.dependency_overrides.update(previous)
        Base.metadata.drop_all(engine)
        engine.dispose()


def sample_candidate(host_count=254, interface_name="Ethernet", ssid=None):
    return LocalNetworkCandidate(
        interface_name=interface_name,
        ip_address="192.168.10.5",
        netmask="255.255.255.0",
        cidr="192.168.10.0/24",
        mac_address="00:11:22:33:44:55",
        is_up=True,
        host_count=host_count,
        scan_eligible=host_count <= 512,
        ssid=ssid,
    )


def test_local_networks_endpoint(discovery_client, monkeypatch):
    monkeypatch.setattr(
        discovery,
        "get_local_networks",
        lambda: [sample_candidate()],
    )

    response = discovery_client.get(
        "/api/v1/discovery/local-networks"
    )

    assert response.status_code == 200
    assert len(response.json()) == 1
    assert response.json()[0]["cidr"] == "192.168.10.0/24"
    assert response.json()[0]["scan_eligible"] is True


def test_scan_registers_detected_devices(discovery_client, monkeypatch):
    monkeypatch.setattr(
        discovery,
        "get_local_networks",
        lambda: [sample_candidate()],
    )

    async def fake_ping_sweep(network, local_ip):
        return ["192.168.10.20"]

    async def fake_arp_table(network):
        return {
            "192.168.10.20": "aa:bb:cc:dd:ee:ff"
        }

    monkeypatch.setattr(discovery, "ping_sweep", fake_ping_sweep)
    monkeypatch.setattr(discovery, "read_arp_table", fake_arp_table)

    response = discovery_client.post(
        "/api/v1/discovery/scan",
        json={"interface_name": "Ethernet"},
    )

    assert response.status_code == 200

    result = response.json()

    assert result["status"] == "completed"
    assert result["network_created"] is True
    assert result["icmp_responses"] == 1
    assert result["new_devices"] == 2
    assert len(result["devices"]) == 2


def test_scan_unknown_interface_returns_404(
    discovery_client,
    monkeypatch,
):
    monkeypatch.setattr(
        discovery,
        "get_local_networks",
        lambda: [],
    )

    response = discovery_client.post(
        "/api/v1/discovery/scan",
        json={"interface_name": "Missing"},
    )

    assert response.status_code == 404


def test_scan_large_subnet_is_rejected(
    discovery_client,
    monkeypatch,
):
    candidate = sample_candidate(host_count=4094)

    monkeypatch.setattr(
        discovery,
        "get_local_networks",
        lambda: [candidate],
    )

    response = discovery_client.post(
        "/api/v1/discovery/scan",
        json={"interface_name": "Ethernet"},
    )

    assert response.status_code == 422



def test_monitoring_disconnect_does_not_change_device_statuses(
    discovery_client,
    monkeypatch,
):
    monkeypatch.setattr(
        discovery,
        "get_local_networks",
        lambda: [sample_candidate()],
    )

    async def fake_ping_sweep(network, local_ip):
        return ["192.168.10.20"]

    async def fake_arp_table(network):
        return {"192.168.10.20": "aa:bb:cc:dd:ee:ff"}

    monkeypatch.setattr(discovery, "ping_sweep", fake_ping_sweep)
    monkeypatch.setattr(discovery, "read_arp_table", fake_arp_table)

    scan = discovery_client.post(
        "/api/v1/discovery/scan",
        json={"interface_name": "Ethernet"},
    )

    assert scan.status_code == 200

    network_id = scan.json()["network_id"]

    devices_before = discovery_client.get(
        "/api/v1/devices",
        params={"network_id": network_id},
    ).json()

    assert devices_before

    statuses_before = {
        device["id"]: device["status"]
        for device in devices_before
    }

    monkeypatch.setattr(
        discovery,
        "get_local_networks",
        lambda: [],
    )

    disconnected = discovery_client.post(
        "/api/v1/discovery/connection-check"
    )

    assert disconnected.status_code == 200
    assert disconnected.json()["monitoring_connected"] is False
    assert disconnected.json()["devices_marked_cached"] == 0

    devices_after_disconnect = discovery_client.get(
        "/api/v1/devices",
        params={"network_id": network_id},
    ).json()

    statuses_after_disconnect = {
        device["id"]: device["status"]
        for device in devices_after_disconnect
    }

    assert statuses_after_disconnect == statuses_before

    monkeypatch.setattr(
        discovery,
        "get_local_networks",
        lambda: [sample_candidate()],
    )

    reconnected = discovery_client.post(
        "/api/v1/discovery/connection-check"
    )

    assert reconnected.status_code == 200
    assert reconnected.json()["monitoring_connected"] is True

    devices_after_reconnect = discovery_client.get(
        "/api/v1/devices",
        params={"network_id": network_id},
    ).json()

    statuses_after_reconnect = {
        device["id"]: device["status"]
        for device in devices_after_reconnect
    }

    assert statuses_after_reconnect == statuses_before


def test_same_cidr_different_wifi_networks_keep_separate_history(
    discovery_client, monkeypatch
):
    from app.api.routes import devices as device_routes

    office = sample_candidate(
        interface_name="Wi-Fi Office", ssid="Office-WLAN"
    )
    guest = sample_candidate(
        interface_name="Wi-Fi Guest", ssid="Guest-WLAN"
    )
    monkeypatch.setattr(
        discovery,
        "get_local_networks",
        lambda: [office, guest],
    )

    async def fake_ping_sweep(network, local_ip):
        return ["192.168.10.20"]

    async def fake_arp_table(network):
        return {"192.168.10.20": "aa:bb:cc:dd:ee:ff"}

    monkeypatch.setattr(discovery, "ping_sweep", fake_ping_sweep)
    monkeypatch.setattr(discovery, "read_arp_table", fake_arp_table)

    first = discovery_client.post(
        "/api/v1/discovery/scan", json={"interface_name": "Wi-Fi Office"}
    )
    second = discovery_client.post(
        "/api/v1/discovery/scan", json={"interface_name": "Wi-Fi Guest"}
    )

    assert first.status_code == 200
    assert second.status_code == 200
    assert first.json()["network_id"] != second.json()["network_id"]

    # Simulate being connected to Office only. Guest remains available as history.
    monkeypatch.setattr(device_routes, "get_local_networks", lambda: [office])
    saved = discovery_client.get("/api/v1/networks")
    assert saved.status_code == 200
    by_id = {item["id"]: item for item in saved.json()}
    assert by_id[first.json()["network_id"]]["connected_now"] is True
    assert by_id[second.json()["network_id"]]["connected_now"] is False
    assert by_id[first.json()["network_id"]]["last_scan_at"] is not None
    assert by_id[second.json()["network_id"]]["last_scan_device_count"] == 2

    office_devices = discovery_client.get(
        "/api/v1/devices", params={"network_id": first.json()["network_id"]}
    ).json()
    guest_devices = discovery_client.get(
        "/api/v1/devices", params={"network_id": second.json()["network_id"]}
    ).json()
    assert len(office_devices) == 2
    assert len(guest_devices) == 2
    assert {item["network_id"] for item in office_devices} == {first.json()["network_id"]}
    assert {item["network_id"] for item in guest_devices} == {second.json()["network_id"]}
