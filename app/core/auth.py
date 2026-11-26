import secrets

from fastapi import Header, HTTPException

from app.core.config import Settings


def require_admin_access(
    x_admin_key: str | None = Header(default=None, alias="X-Admin-Key"),
    tailscale_user_login: str | None = Header(default=None, alias="Tailscale-User-Login"),
):
    """Allow a configured admin key or an allowlisted Tailscale Serve identity.

    Identity headers are trusted only when explicitly enabled and the upstream
    application is bound to localhost behind Tailscale Serve. Never expose this
    backend directly to a LAN or the public internet while trusting these headers.
    """
    settings = Settings()
    expected_key = settings.admin_api_key
    if expected_key and x_admin_key and secrets.compare_digest(x_admin_key, expected_key):
        return {"method": "admin_key", "identity": None}

    if settings.tailscale_trust_identity_headers and tailscale_user_login:
        allowed_users = {
            item.strip().casefold()
            for item in settings.tailscale_admin_users.split(",")
            if item.strip()
        }
        if tailscale_user_login.casefold() in allowed_users:
            return {"method": "tailscale_identity", "identity": tailscale_user_login}

    if not expected_key and not settings.tailscale_trust_identity_headers:
        raise HTTPException(status_code=503, detail="Administrator access is not configured")
    raise HTTPException(status_code=401, detail="Administrator authentication required")
