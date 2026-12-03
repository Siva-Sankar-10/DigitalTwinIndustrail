"""Local user authentication with scrypt password verifiers and signed sessions."""

from __future__ import annotations

import base64
import hashlib
import hmac
import json
import secrets
import time

from app.core.config import Settings


SESSION_SECONDS = 30 * 60
SCRYPT_N = 2**14
SCRYPT_R = 8
SCRYPT_P = 1
SCRYPT_LENGTH = 32


def _b64encode(value: bytes) -> str:
    return base64.urlsafe_b64encode(value).decode("ascii").rstrip("=")


def _b64decode(value: str) -> bytes:
    return base64.urlsafe_b64decode(value + "=" * (-len(value) % 4))


def hash_password(password: str) -> str:
    if len(password) < 12 or len(password) > 256:
        raise ValueError("Password must be between 12 and 256 characters")
    salt = secrets.token_bytes(16)
    digest = hashlib.scrypt(
        password.encode("utf-8"),
        salt=salt,
        n=SCRYPT_N,
        r=SCRYPT_R,
        p=SCRYPT_P,
        dklen=SCRYPT_LENGTH,
        maxmem=64 * 1024 * 1024,
    )
    return "$".join(("scrypt", str(SCRYPT_N), str(SCRYPT_R), str(SCRYPT_P), _b64encode(salt), _b64encode(digest)))


def verify_password(password: str, verifier: str) -> bool:
    try:
        algorithm, n, r, p, salt_text, digest_text = verifier.split("$", 5)
        if algorithm != "scrypt":
            return False
        expected = _b64decode(digest_text)
        actual = hashlib.scrypt(
            password.encode("utf-8"),
            salt=_b64decode(salt_text),
            n=int(n),
            r=int(r),
            p=int(p),
            dklen=len(expected),
            maxmem=64 * 1024 * 1024,
        )
        return hmac.compare_digest(actual, expected)
    except (ValueError, TypeError, MemoryError):
        return False


def _signing_key() -> bytes:
    key = Settings().auth_secret_key
    if not key or len(key.encode("utf-8")) < 32:
        raise RuntimeError("TWINGUARD_AUTH_SECRET_KEY must contain at least 32 bytes")
    return key.encode("utf-8")


def create_session_token(*, user_id: str, username: str, role: str) -> tuple[str, int]:
    now = int(time.time())
    claims = {
        "sub": user_id,
        "username": username,
        "role": role,
        "iat": now,
        "exp": now + SESSION_SECONDS,
        "jti": secrets.token_urlsafe(16),
    }
    payload = _b64encode(json.dumps(claims, separators=(",", ":")).encode("utf-8"))
    signature = _b64encode(hmac.new(_signing_key(), payload.encode("ascii"), hashlib.sha256).digest())
    return f"{payload}.{signature}", claims["exp"]


def verify_session_token(token: str) -> dict | None:
    try:
        payload, signature = token.split(".", 1)
        expected = hmac.new(_signing_key(), payload.encode("ascii"), hashlib.sha256).digest()
        if not hmac.compare_digest(_b64decode(signature), expected):
            return None
        claims = json.loads(_b64decode(payload))
        if not isinstance(claims, dict) or int(claims.get("exp", 0)) <= int(time.time()):
            return None
        if not all(claims.get(field) for field in ("sub", "username", "role", "jti")):
            return None
        return claims
    except (ValueError, TypeError, json.JSONDecodeError, RuntimeError):
        return None
