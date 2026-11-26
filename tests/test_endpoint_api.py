import os


def enrollment_payload():
    return {
        "hostname": "test-endpoint",
        "operating_system": "Windows",
        "os_release": "11",
        "architecture": "AMD64",
    }


def telemetry_payload():
    return {
        "agent_version": "0.2.0",
        "collected_at": "2026-11-11T12:00:00+00:00",
        "host": {
            "hostname": "test-endpoint",
            "operating_system": "Windows",
            "os_release": "11",
            "architecture": "AMD64",
            "python_version": "3.12.10",
        },
        "resources": {
            "cpu_percent": 12.5,
            "memory_percent": 40.0,
            "memory_total_bytes": 100000,
            "memory_available_bytes": 60000,
            "disk_percent": 50.0,
            "disk_total_bytes": 200000,
            "disk_used_bytes": 100000,
            "disk_free_bytes": 100000,
        },
        "processes": [
            {
                "pid": 100,
                "name": "example.exe",
                "parent_pid": 1,
                "executable_path": "C:\\example.exe",
                "executable_sha256": None,
                "hash_status": "unavailable",
            }
        ],
        "connections": [],
        "network_interfaces": [
            {
                "name": "vEthernet (WSL)",
                "is_up": True,
                "mtu": 1500,
                "speed_mbps": 1000,
                "is_virtual": True,
                "virtual_type": "hyper-v",
                "addresses": [{"family": "AF_INET", "address": "172.20.0.1", "netmask": "255.255.240.0"}],
            }
        ],
        "listening_ports": [
            {
                "pid": 100,
                "process_name": "example.exe",
                "protocol": "tcp",
                "local_address": {"ip": "0.0.0.0", "port": 8080},
                "state": "LISTEN",
            }
        ],
        "collection_summary": {
            "process_count": 1,
            "connection_count": 0,
            "new_hashes_created": 0,
            "processes_truncated": False,
            "connections_truncated": False,
            "errors": [],
        },
    }


def test_enrollment_requires_configured_key(client, monkeypatch):
    monkeypatch.setenv("TWINGUARD_ENROLLMENT_KEY", "")

    response = client.post(
        "/api/v1/endpoint/enroll",
        json=enrollment_payload(),
    )

    assert response.status_code == 503


def test_enrollment_rejects_wrong_key(client, monkeypatch):
    monkeypatch.setenv("TWINGUARD_ENROLLMENT_KEY", "test-enrollment-secret")

    response = client.post(
        "/api/v1/endpoint/enroll",
        headers={"X-Enrollment-Key": "wrong-key"},
        json=enrollment_payload(),
    )

    assert response.status_code == 401


def test_enrollment_and_authenticated_telemetry(client, monkeypatch):
    monkeypatch.setenv("TWINGUARD_ENROLLMENT_KEY", "test-enrollment-secret")

    enrollment = client.post(
        "/api/v1/endpoint/enroll",
        headers={"X-Enrollment-Key": "test-enrollment-secret"},
        json=enrollment_payload(),
    )

    assert enrollment.status_code == 201
    credentials = enrollment.json()
    assert credentials["token"].startswith("tge_")

    telemetry = client.post(
        "/api/v1/endpoint/telemetry",
        headers={
            "X-Agent-ID": credentials["agent_id"],
            "Authorization": f"Bearer {credentials['token']}",
        },
        json=telemetry_payload(),
    )

    assert telemetry.status_code == 200
    assert telemetry.json()["accepted"] is True
    assert telemetry.json()["process_count"] == 1

    monkeypatch.setenv("TWINGUARD_ADMIN_API_KEY", "test-admin-secret")
    virtual_ports = client.get("/api/v1/endpoint/virtual-ports", headers={"X-Admin-Key": "test-admin-secret"})
    assert virtual_ports.status_code == 200
    endpoint_data = virtual_ports.json()["agents"][0]
    assert endpoint_data.get("virtual_interfaces", []) == []
    assert endpoint_data["listening_ports"][0]["local_address"]["port"] == 8080

    second = client.post(
        "/api/v1/endpoint/telemetry",
        headers={
            "X-Agent-ID": credentials["agent_id"],
            "Authorization": f"Bearer {credentials['token']}",
        },
        json=telemetry_payload(),
    )

    assert second.status_code == 200


def test_telemetry_rejects_missing_authentication(client):
    response = client.post(
        "/api/v1/endpoint/telemetry",
        json=telemetry_payload(),
    )

    assert response.status_code == 401


def test_telemetry_rejects_invalid_process_count(client, monkeypatch):
    monkeypatch.setenv("TWINGUARD_ENROLLMENT_KEY", "test-enrollment-secret")

    payload = telemetry_payload()
    payload["processes"] = [
        {
            "pid": index + 1,
            "name": "test",
            "parent_pid": 1,
            "executable_path": None,
            "executable_sha256": None,
            "hash_status": "unavailable",
        }
        for index in range(201)
    ]
    payload["collection_summary"]["process_count"] = 201

    response = client.post(
        "/api/v1/endpoint/telemetry",
        headers={
            "X-Agent-ID": "not-a-real-agent",
            "Authorization": "Bearer invalid",
        },
        json=payload,
    )

    assert response.status_code == 422
