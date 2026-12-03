def test_root_endpoint(client):
    response = client.get("/")

    assert response.status_code == 200

    content_type = response.headers.get("content-type", "")

    if "application/json" in content_type:
        body = response.json()
        assert body["name"] == "TwinGuard Edge"
        assert body["message"] == "TwinGuard Edge backend is running. Build the Flutter web frontend to serve the dashboard at /."
    else:
        assert "text/html" in content_type
        assert "<html" in response.text.lower()

def test_health_endpoint(client):
    response = client.get("/health")

    assert response.status_code == 200

    body = response.json()

    assert body["status"] == "healthy"
    assert body["database"] == "connected"


def test_system_information(client):
    response = client.get("/api/v1/system")

    assert response.status_code == 200

    body = response.json()

    assert body["phase"] == 3
    assert body["capabilities"]["database_foundation"] is True
    assert body["capabilities"]["network_discovery"] is True
    assert body["capabilities"]["sandbox_failure_simulation"] is True
    assert body["capabilities"]["physical_switch_port_status"] is False


def test_tailscale_auth_status_reports_booleans_without_identity(monkeypatch, client):
    monkeypatch.setenv("TAILSCALE_TRUST_IDENTITY_HEADERS", "true")
    monkeypatch.setenv("TAILSCALE_ADMIN_USERS", "admin@example.com")
    response = client.get(
        "/api/v1/auth/status",
        headers={"Tailscale-User-Login": "admin@example.com"},
    )
    assert response.status_code == 200
    body = response.json()
    assert body["tailscale_identity_mode"] is True
    assert body["identity_header_present"] is True
    assert body["admin_allowlist_configured"] is True
    assert body["identity_authorized"] is True
    assert "admin@example.com" not in response.text


def test_tailscale_guard_blocks_missing_identity_but_status_is_accessible(monkeypatch, client):
    monkeypatch.setenv("TAILSCALE_TRUST_IDENTITY_HEADERS", "true")
    monkeypatch.setenv("TAILSCALE_ADMIN_USERS", "admin@example.com")

    status_response = client.get(
        "/api/v1/auth/status",
        headers={"Tailscale-User-Login": ""},
    )
    protected_response = client.get(
        "/api/v1/networks",
        headers={"Tailscale-User-Login": ""},
    )

    assert status_response.status_code == 200
    assert status_response.json()["identity_header_present"] is False
    assert protected_response.status_code == 401