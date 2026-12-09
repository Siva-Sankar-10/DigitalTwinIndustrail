from datetime import datetime, timezone
import hashlib
import os


def _network(client):
    response = client.post("/api/v1/networks", json={"name": "Lab LAN", "cidr": "192.168.44.0/24", "gateway_ip": "192.168.44.1"})
    assert response.status_code == 201
    return response.json()


def _device(client, network_id, ip, hostname, kind, mac):
    response = client.post("/api/v1/devices/observations", json={
        "network_id": network_id,
        "source": "manual_inventory",
        "confidence": 95,
        "mac_address": mac,
        "ip_address": ip,
        "hostname": hostname,
        "device_type": kind,
    })
    assert response.status_code == 200
    return response.json()["device"]


def _enroll(client, monkeypatch):
    monkeypatch.setenv("TWINGUARD_ENROLLMENT_KEY", "test-enrollment-secret")
    response = client.post("/api/v1/endpoint/enroll", headers={"X-Enrollment-Key": "test-enrollment-secret"}, json={
        "hostname": "lab-pc", "operating_system": "Windows", "os_release": "11", "architecture": "AMD64"
    })
    assert response.status_code == 201
    return response.json()


def test_remote_management_requires_admin_key_and_queues_allowlisted_action(client, monkeypatch):
    network = _network(client)
    _device(client, network["id"], "192.168.44.10", "lab-pc", "computer", "AA-BB-CC-DD-EE-10")
    credentials = _enroll(client, monkeypatch)
    monkeypatch.setenv("TWINGUARD_ADMIN_API_KEY", "admin-test-secret")

    denied = client.post(
    "/api/v1/remote/actions",
    headers={"Tailscale-User-Login": ""},
    json={
        "agent_id": credentials["agent_id"],
        "action_type": "list_services",
    },
)
    assert denied.status_code == 401

    queued = client.post("/api/v1/remote/actions", headers={"X-Admin-Key": "admin-test-secret"}, json={"agent_id": credentials["agent_id"], "action_type": "list_services"})
    assert queued.status_code == 201
    action_id = queued.json()["id"]

    headers = {"X-Agent-ID": credentials["agent_id"], "Authorization": f"Bearer {credentials['token']}"}
    polled = client.get("/api/v1/endpoint/commands/poll", headers=headers)
    assert polled.status_code == 200
    assert polled.json()["action"]["id"] == action_id

    result = client.post(f"/api/v1/endpoint/commands/{action_id}/result", headers=headers, json={"result": {"supported": True, "services": []}})
    assert result.status_code == 200
    assert result.json()["status"] == "completed"


def test_sandbox_router_failure_is_model_only_and_marks_potential_impact(client):
    network = _network(client)
    router = _device(client, network["id"], "192.168.44.1", "lab-router", "router", "AA-BB-CC-DD-EE-01")
    workstation = _device(client, network["id"], "192.168.44.20", "lab-workstation", "computer", "AA-BB-CC-DD-EE-20")

    response = client.post("/api/v1/sandbox/simulations", json={"network_id": network["id"], "scenario": "router_failure", "target_device_id": router["id"]})
    assert response.status_code == 200
    data = response.json()
    assert data["simulation_only"] is True
    assert data["real_network_modified"] is False
    assert data["packets_sent"] is False
    assert data["potentially_affected_devices"][0]["device_id"] == workstation["id"]
    assert data["potentially_affected_devices"][0]["impact_classification"] == "potentially_affected"


def test_virtual_ports_api_returns_empty_until_agent_telemetry(client, monkeypatch):
    monkeypatch.setenv("TWINGUARD_ADMIN_API_KEY", "admin-test-secret")
    response = client.get("/api/v1/endpoint/virtual-ports", headers={"X-Admin-Key": "admin-test-secret"})
    assert response.status_code == 200
    assert response.json()["agents"] == []


def test_remote_management_accepts_allowlisted_tailscale_identity(client, monkeypatch):
    network = _network(client)
    _device(client, network["id"], "192.168.44.10", "lab-pc", "computer", "AA-BB-CC-DD-EE-10")
    credentials = _enroll(client, monkeypatch)
    monkeypatch.setenv("TAILSCALE_TRUST_IDENTITY_HEADERS", "true")
    monkeypatch.setenv("TAILSCALE_ADMIN_USERS", "admin@example.com")

    queued = client.post(
        "/api/v1/remote/actions",
        headers={"Tailscale-User-Login": "admin@example.com"},
        json={"agent_id": credentials["agent_id"], "action_type": "list_listening_ports"},
    )
    assert queued.status_code == 201


def test_remote_management_rejects_non_allowlisted_tailscale_identity(client, monkeypatch):
    monkeypatch.setenv("TAILSCALE_TRUST_IDENTITY_HEADERS", "true")
    monkeypatch.setenv("TAILSCALE_ADMIN_USERS", "admin@example.com")

    response = client.get("/api/v1/remote/actions", headers={"Tailscale-User-Login": "other@example.com"})
    assert response.status_code == 401


def test_tailnet_mode_blocks_non_allowlisted_browser_api_requests(client, monkeypatch):
    monkeypatch.setenv("TAILSCALE_TRUST_IDENTITY_HEADERS", "true")
    monkeypatch.setenv("TAILSCALE_ADMIN_USERS", "admin@example.com")

    denied = client.get("/api/v1/remote/actions", headers={"Tailscale-User-Login": "intruder@example.com"})
    assert denied.status_code == 401

    allowed = client.get("/api/v1/remote/actions", headers={"Tailscale-User-Login": "admin@example.com"})
    assert allowed.status_code == 200

