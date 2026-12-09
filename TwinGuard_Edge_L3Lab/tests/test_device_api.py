import pytest

from fastapi.testclient import TestClient
from sqlalchemy import create_engine, event
from sqlalchemy.orm import sessionmaker
from sqlalchemy.pool import StaticPool

from app.db.base import Base
from app.db.session import get_db
from app.main import app


@pytest.fixture
def api_client():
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

    previous_overrides = app.dependency_overrides.copy()
    app.dependency_overrides[get_db] = override_get_db

    try:
        with TestClient(
    app,
    headers={"Tailscale-User-Login": "twinguard-test@example.invalid"},
) as client:
            yield client
    finally:
        app.dependency_overrides.clear()
        app.dependency_overrides.update(previous_overrides)
        Base.metadata.drop_all(engine)
        engine.dispose()


def create_test_network(client):
    response = client.post(
        "/api/v1/networks",
        json={
            "name": "Test Network",
            "cidr": "192.168.10.0/24",
            "gateway_ip": "192.168.10.1",
            "description": "Automated API test network",
        },
    )

    assert response.status_code == 201
    return response.json()


def test_create_and_list_network(api_client):
    network = create_test_network(api_client)

    response = api_client.get("/api/v1/networks")

    assert response.status_code == 200
    assert len(response.json()) == 1
    assert response.json()[0]["id"] == network["id"]


def test_register_and_retrieve_device(api_client):
    network = create_test_network(api_client)

    response = api_client.post(
        "/api/v1/devices/observations",
        json={
            "network_id": network["id"],
            "source": "manual_test",
            "confidence": 95,
            "mac_address": "AA-BB-CC-DD-EE-FF",
            "ip_address": "192.168.10.20",
            "hostname": "test-laptop",
            "device_type": "computer",
        },
    )

    assert response.status_code == 200

    registered = response.json()
    assert registered["created"] is True
    assert registered["device"]["hostname"] == "test-laptop"

    device_id = registered["device"]["id"]

    devices_response = api_client.get("/api/v1/devices")

    assert devices_response.status_code == 200
    assert len(devices_response.json()) == 1
    assert devices_response.json()[0]["id"] == device_id

    detail_response = api_client.get(
        f"/api/v1/devices/{device_id}"
    )

    assert detail_response.status_code == 200
    assert detail_response.json()["interfaces"][0]["ip_address"] == "192.168.10.20"

    history_response = api_client.get(
        f"/api/v1/devices/{device_id}/observations"
    )

    assert history_response.status_code == 200
    assert len(history_response.json()) == 1
    assert history_response.json()[0]["source"] == "manual_test"


def test_repeated_mac_updates_existing_device(api_client):
    network = create_test_network(api_client)

    payload = {
        "network_id": network["id"],
        "source": "manual_test",
        "confidence": 95,
        "mac_address": "aa:bb:cc:dd:ee:ff",
        "ip_address": "192.168.10.20",
        "hostname": "test-laptop",
    }

    first = api_client.post(
        "/api/v1/devices/observations",
        json=payload,
    )

    assert first.status_code == 200

    original_id = first.json()["device"]["id"]

    payload["ip_address"] = "192.168.10.30"

    second = api_client.post(
        "/api/v1/devices/observations",
        json=payload,
    )

    assert second.status_code == 200
    assert second.json()["created"] is False
    assert second.json()["device"]["id"] == original_id
    assert second.json()["device"]["interfaces"][0]["ip_address"] == "192.168.10.30"


def test_ip_collision_requires_review(api_client):
    network = create_test_network(api_client)

    first = api_client.post(
        "/api/v1/devices/observations",
        json={
            "network_id": network["id"],
            "source": "manual_test",
            "confidence": 90,
            "mac_address": "aa:bb:cc:dd:ee:ff",
            "ip_address": "192.168.10.20",
            "hostname": "device-one",
        },
    )

    assert first.status_code == 200

    second = api_client.post(
        "/api/v1/devices/observations",
        json={
            "network_id": network["id"],
            "source": "manual_test",
            "confidence": 90,
            "mac_address": "aa:bb:cc:dd:ee:11",
            "ip_address": "192.168.10.20",
            "hostname": "device-two",
        },
    )

    assert second.status_code == 409
    assert second.json()["detail"]["decision"] == "review_required"


def test_unknown_device_returns_404(api_client):
    response = api_client.get(
        "/api/v1/devices/does-not-exist"
    )

    assert response.status_code == 404
from datetime import datetime, timedelta, timezone


def test_manual_observation_does_not_claim_device_is_active(api_client):
    network = create_test_network(api_client)

    response = api_client.post(
        "/api/v1/devices/observations",
        json={
            "network_id": network["id"],
            "source": "manual_test",
            "confidence": 95,
            "mac_address": "aa:bb:cc:dd:ee:01",
            "ip_address": "192.168.10.21",
            "hostname": "manual-device",
        },
    )

    assert response.status_code == 200

    device = response.json()["device"]

    assert device["identity_state"] == "new"
    assert device["status"] == "unknown"
    assert device["last_positive_seen_at"] is None


def test_repeated_mac_identifies_device_without_claiming_reachability(
    api_client,
):
    network = create_test_network(api_client)

    payload = {
        "network_id": network["id"],
        "source": "manual_test",
        "confidence": 95,
        "mac_address": "aa:bb:cc:dd:ee:02",
        "ip_address": "192.168.10.22",
        "hostname": "repeat-device",
    }

    first = api_client.post(
        "/api/v1/devices/observations",
        json=payload,
    )

    assert first.status_code == 200
    assert first.json()["device"]["identity_state"] == "new"

    payload["ip_address"] = "192.168.10.23"

    second = api_client.post(
        "/api/v1/devices/observations",
        json=payload,
    )

    assert second.status_code == 200

    device = second.json()["device"]

    assert device["identity_state"] == "identified"
    assert device["status"] == "unknown"
    assert device["interfaces"][0]["ip_address"] == "192.168.10.23"


def test_positive_discovery_observation_marks_device_active(api_client):
    network = create_test_network(api_client)

    response = api_client.post(
        "/api/v1/devices/observations",
        json={
            "network_id": network["id"],
            "source": "icmp_arp",
            "confidence": 95,
            "mac_address": "aa:bb:cc:dd:ee:03",
            "ip_address": "192.168.10.24",
            "hostname": "discovered-device",
        },
    )

    assert response.status_code == 200

    device = response.json()["device"]

    assert device["identity_state"] == "new"
    assert device["status"] == "active"
    assert device["last_positive_seen_at"] is not None


def test_newer_positive_observation_updates_last_positive_timestamp(
    api_client,
):
    network = create_test_network(api_client)

    payload = {
        "network_id": network["id"],
        "source": "icmp_arp",
        "confidence": 95,
        "mac_address": "aa:bb:cc:dd:ee:13",
        "ip_address": "192.168.10.33",
        "hostname": "timestamp-device",
    }

    first = api_client.post(
        "/api/v1/devices/observations",
        json=payload,
    )

    assert first.status_code == 200
    first_device = first.json()["device"]
    first_timestamp = first_device["last_positive_seen_at"]

    assert first_timestamp is not None

    payload["ip_address"] = "192.168.10.34"

    second = api_client.post(
        "/api/v1/devices/observations",
        json=payload,
    )

    assert second.status_code == 200
    second_device = second.json()["device"]

    assert second_device["status"] == "active"
    assert second_device["last_positive_seen_at"] is not None
    assert (
        datetime.fromisoformat(second_device["last_positive_seen_at"])
        >= datetime.fromisoformat(first_timestamp)
    )


def test_device_list_filters_status_and_identity_state(api_client):
    network = create_test_network(api_client)

    manual = api_client.post(
        "/api/v1/devices/observations",
        json={
            "network_id": network["id"],
            "source": "manual_test",
            "confidence": 95,
            "mac_address": "aa:bb:cc:dd:ee:04",
            "ip_address": "192.168.10.25",
            "hostname": "unknown-device",
        },
    )

    active = api_client.post(
        "/api/v1/devices/observations",
        json={
            "network_id": network["id"],
            "source": "icmp",
            "confidence": 70,
            "ip_address": "192.168.10.26",
            "hostname": "active-device",
        },
    )

    assert manual.status_code == 200
    assert active.status_code == 200

    active_response = api_client.get(
        "/api/v1/devices",
        params={"status": "active"},
    )

    unknown_response = api_client.get(
        "/api/v1/devices",
        params={"status": "unknown"},
    )

    new_response = api_client.get(
        "/api/v1/devices",
        params={"identity_state": "new"},
    )

    assert active_response.status_code == 200
    assert unknown_response.status_code == 200
    assert new_response.status_code == 200

    assert len(active_response.json()) == 1
    assert len(unknown_response.json()) == 1
    assert len(new_response.json()) == 2


def test_stale_observation_does_not_overwrite_current_device_data(
    api_client,
):
    network = create_test_network(api_client)

    current_time = datetime.now(timezone.utc)

    payload = {
        "network_id": network["id"],
        "source": "icmp_arp",
        "confidence": 95,
        "mac_address": "aa:bb:cc:dd:ee:05",
        "ip_address": "192.168.10.27",
        "hostname": "current-device",
        "observed_at": current_time.isoformat(),
    }

    first = api_client.post(
        "/api/v1/devices/observations",
        json=payload,
    )

    assert first.status_code == 200

    original_device = first.json()["device"]
    original_last_seen = original_device["last_seen_at"]
    original_last_positive = original_device["last_positive_seen_at"]

    assert original_last_positive is not None

    payload["ip_address"] = "192.168.10.28"
    payload["hostname"] = "old-device-name"
    payload["observed_at"] = (
        current_time - timedelta(minutes=10)
    ).isoformat()

    second = api_client.post(
        "/api/v1/devices/observations",
        json=payload,
    )

    assert second.status_code == 200

    updated_device = second.json()["device"]

    assert updated_device["interfaces"][0]["ip_address"] == "192.168.10.27"
    assert updated_device["hostname"] == "current-device"
    assert updated_device["last_seen_at"] == original_last_seen
    assert updated_device["last_positive_seen_at"] == original_last_positive
    assert updated_device["status"] == "active"


def test_invalid_device_status_filter_returns_422(api_client):
    response = api_client.get(
        "/api/v1/devices",
        params={"status": "compromised"},
    )

    assert response.status_code == 422


def test_invalid_identity_state_filter_returns_422(api_client):
    response = api_client.get(
        "/api/v1/devices",
        params={"identity_state": "unknown"},
    )

    assert response.status_code == 422