from collections import defaultdict, deque
import ipaddress
import re
import threading
import time
from urllib.parse import urlsplit

from fastapi import APIRouter, Depends, Header, HTTPException, Request
from pydantic import BaseModel, ConfigDict, Field
from sqlalchemy.orm import Session

from app.core.config import Settings
from app.db.session import get_db
from app.models.accounts import AppUser, AuditEvent
from app.services.user_auth import create_session_token, verify_password, verify_session_token


router = APIRouter(prefix="/api/v1/auth", tags=["User Authorization"])
_attempts: dict[str, deque[float]] = defaultdict(deque)
_attempt_lock = threading.Lock()
_WINDOW_SECONDS = 10 * 60
_MAX_FAILED_ATTEMPTS = 5
_USERNAME = re.compile(r"^[a-zA-Z0-9_.@-]{3,120}$")
ROLE_NAMES = {"viewer", "analyst", "network_admin", "admin"}


def _is_local_development_client(request: Request) -> bool:
    """Allow loopback browsers and explicitly configured lab-subnet clients in development."""
    settings = Settings()
    if settings.app_env.strip().casefold() not in {"development", "dev"}:
        return False

    client_host = request.client.host if request.client else ""
    try:
        client_ip = ipaddress.ip_address(client_host)
    except ValueError:
        return False

    if client_ip.is_loopback:
        source = request.headers.get("origin", "").strip()
        if not source:
            source = request.headers.get("referer", "").strip()
        if not source:
            return False
        try:
            parsed = urlsplit(source)
            return (
                parsed.scheme == "http"
                and parsed.hostname in {"localhost", "127.0.0.1", "::1"}
            )
        except ValueError:
            return False

    if not client_ip.is_private:
        return False

    for raw_network in settings.management_cidrs.split(","):
        value = raw_network.strip()
        if not value:
            continue
        try:
            network = ipaddress.ip_network(value, strict=False)
        except ValueError:
            continue
        if client_ip in network:
            return True
    return False


class LoginRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")
    username: str = Field(min_length=3, max_length=120)
    password: str = Field(min_length=1, max_length=256)


def _audit(db: Session, actor: str, action: str, outcome: str, target: str | None = None):
    db.add(AuditEvent(actor=actor[:120], action=action, outcome=outcome, target=target))
    db.commit()


def _rate_key(request: Request, username: str) -> str:
    host = request.client.host if request.client else "unknown"
    return f"{host}|{username.casefold()}"


def _is_rate_limited(key: str) -> bool:
    now = time.monotonic()
    with _attempt_lock:
        attempts = _attempts[key]
        while attempts and now - attempts[0] > _WINDOW_SECONDS:
            attempts.popleft()
        return len(attempts) >= _MAX_FAILED_ATTEMPTS


def _record_failure(key: str) -> None:
    now = time.monotonic()
    with _attempt_lock:
        attempts = _attempts[key]
        while attempts and now - attempts[0] > _WINDOW_SECONDS:
            attempts.popleft()
        attempts.append(now)


def _clear_failures(key: str) -> None:
    with _attempt_lock:
        _attempts.pop(key, None)


def _trusted_tailscale_user(request: Request) -> dict | None:
    settings = Settings()
    if not settings.tailscale_trust_identity_headers:
        return None
    identity = request.headers.get("Tailscale-User-Login", "").strip().casefold()
    allowlist = {
        item.strip().casefold()
        for item in settings.tailscale_admin_users.split(",")
        if item.strip()
    }
    if identity and identity in allowlist:
        return {"sub": f"tailscale:{identity}", "username": identity, "role": "admin"}
    return None


def require_current_user(
    request: Request,
    authorization: str | None = Header(default=None),
    db: Session = Depends(get_db),
):
    tailscale_user = _trusted_tailscale_user(request)
    if tailscale_user:
        request.state.current_user = tailscale_user
        return tailscale_user

    if _is_local_development_client(request):
        local_user = {
            "sub": "local-development",
            "username": "Local operator",
            "role": "admin",
        }
        request.state.current_user = local_user
        return local_user

    settings = Settings()
    if not settings.auth_secret_key or len(settings.auth_secret_key.encode("utf-8")) < 32:
        raise HTTPException(status_code=503, detail="User authentication is not configured.")
    scheme, separator, token = (authorization or "").partition(" ")
    claims = verify_session_token(token) if separator and scheme.casefold() == "bearer" else None
    if claims is None:
        raise HTTPException(status_code=401, detail="Sign in is required.", headers={"WWW-Authenticate": "Bearer"})
    user = db.get(AppUser, claims["sub"])
    if user is None or not user.is_active:
        raise HTTPException(status_code=401, detail="Sign in is required.", headers={"WWW-Authenticate": "Bearer"})
    current_claims = {
        "sub": user.id,
        "username": user.username,
        "role": user.role,
    }
    request.state.current_user = current_claims
    return current_claims


def require_roles(*roles: str):
    allowed = set(roles)

    def dependency(user: dict = Depends(require_current_user)):
        if user.get("role") not in allowed:
            raise HTTPException(status_code=403, detail="Your account cannot perform this action.")
        return user

    return dependency


@router.post("/login")
def login(payload: LoginRequest, request: Request, db: Session = Depends(get_db)):
    settings = Settings()
    if not settings.auth_secret_key or len(settings.auth_secret_key.encode("utf-8")) < 32:
        raise HTTPException(status_code=503, detail="User authentication is not configured.")
    if not _USERNAME.fullmatch(payload.username):
        raise HTTPException(status_code=401, detail="Invalid username or password.")

    username = payload.username.strip().casefold()
    key = _rate_key(request, username)
    if _is_rate_limited(key):
        _audit(db, username, "login", "rate_limited")
        raise HTTPException(status_code=429, detail="Too many failed sign-in attempts. Try again later.")

    user = db.query(AppUser).filter(AppUser.username == username).first()
    authenticated = bool(
        user
        and user.is_active
        and verify_password(payload.password, user.password_verifier)
    )
    if not authenticated:
        _record_failure(key)
        _audit(db, username, "login", "denied")
        raise HTTPException(status_code=401, detail="Invalid username or password.")

    _clear_failures(key)
    token, expires_at = create_session_token(
        user_id=user.id,
        username=user.username,
        role=user.role,
    )
    _audit(db, user.username, "login", "success")
    return {
        "access_token": token,
        "token_type": "bearer",
        "expires_at": expires_at,
        "user": {"id": user.id, "username": user.username, "role": user.role},
    }


@router.get("/me")
def who_am_i(user: dict = Depends(require_current_user)):
    return {key: user.get(key) for key in ("sub", "username", "role")}
