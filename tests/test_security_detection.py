from datetime import datetime, timezone
from types import SimpleNamespace

from app.services.security_detection import detect_snapshot_findings


def _objects(path=r"C:\Users\tester\AppData\Local\Temp\dropper.exe"):
    agent = SimpleNamespace(
        id="agent-1",
        hostname="workstation-01",
        operating_system="Windows",
        last_seen_at=datetime.now(timezone.utc),
    )
    process = {
        "pid": 4321,
        "name": "dropper.exe",
        "executable_path": path,
        "executable_sha256": "a" * 64,
    }
    connection = {
        "pid": 4321,
        "protocol": "tcp",
        "status": "ESTABLISHED",
        "remote_address": {"ip": "8.8.8.8", "port": 443},
    }
    snapshot = SimpleNamespace(
        payload={"processes": [process], "connections": [connection]},
        collected_at=datetime.now(timezone.utc),
    )
    device = SimpleNamespace(
        id="device-1",
        hostname="workstation-01",
        network_id="network-1",
        status="active",
        interfaces=[SimpleNamespace(ip_address="192.168.1.20")],
        network=SimpleNamespace(name="Office LAN"),
    )
    return agent, snapshot, device


def test_detects_multi_signal_suspicious_process_activity():
    agent, snapshot, device = _objects()
    findings = detect_snapshot_findings(agent=agent, snapshot=snapshot, device=device)
    assert len(findings) == 1
    finding = findings[0]
    assert finding["process"]["pid"] == 4321
    assert finding["device"]["hostname"] == "workstation-01"
    assert finding["device"]["network_name"] == "Office LAN"
    assert finding["malware_confirmed"] is False
    assert finding["process_attribution"] == "associated_process_not_proven_entry_cause"


def test_does_not_flag_temp_process_without_external_connection():
    agent, snapshot, device = _objects()
    snapshot.payload["connections"] = []
    assert detect_snapshot_findings(agent=agent, snapshot=snapshot, device=device) == []


def test_does_not_flag_process_without_hash():
    agent, snapshot, device = _objects()
    snapshot.payload["processes"][0]["executable_sha256"] = None
    assert detect_snapshot_findings(agent=agent, snapshot=snapshot, device=device) == []


def test_does_not_flag_process_with_private_remote_ip():
    agent, snapshot, device = _objects()
    snapshot.payload["connections"][0]["remote_address"]["ip"] = "192.168.1.1"
    assert detect_snapshot_findings(agent=agent, snapshot=snapshot, device=device) == []


def test_does_not_generate_pid_for_unmatched_network_device():
    agent, snapshot, _ = _objects()
    assert detect_snapshot_findings(agent=agent, snapshot=snapshot, device=None) == []


def test_security_api_returns_clear_state_when_no_detection_exists(client):
    response = client.get("/api/v1/security/findings")
    assert response.status_code == 200
    payload = response.json()
    assert payload["status"] == "clear"
    assert payload["count"] == 0
    assert payload["findings"] == []
    assert "No threats detected" in payload["message"]
