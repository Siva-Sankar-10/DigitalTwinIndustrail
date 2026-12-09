"""Non-invasive source/configuration checks for the local lab application."""

from pathlib import Path

from app.api.routes.auth import _MAX_FAILED_ATTEMPTS, _WINDOW_SECONDS
from app.core.config import Settings


def run_local_security_checks(project_root: Path) -> dict:
    python_root = project_root / "app"
    flutter_root = project_root / "frontend" / "lib"
    sql_review: list[str] = []
    xss_review: list[str] = []
    shell_review: list[str] = []

    if python_root.is_dir():
        for source in python_root.rglob("*.py"):
            if source.name == "security_lab_checks.py":
                continue
            try:
                lines = source.read_text(encoding="utf-8").splitlines()
            except OSError:
                continue
            for number, line in enumerate(lines, start=1):
                stripped = line.strip()
                if any(marker in stripped for marker in ("text(f\"", "text(f'", "execute(f\"", "execute(f'")):
                    sql_review.append(f"{source.relative_to(project_root)}:{number}")
                if "shell=True" in stripped:
                    shell_review.append(f"{source.relative_to(project_root)}:{number}")

    if flutter_root.is_dir():
        unsafe_markers = ("innerHtml", "dangerouslySetInnerHTML", "Html(data:")
        for source in flutter_root.rglob("*.dart"):
            try:
                lines = source.read_text(encoding="utf-8").splitlines()
            except OSError:
                continue
            for number, line in enumerate(lines, start=1):
                if any(marker in line for marker in unsafe_markers):
                    xss_review.append(f"{source.relative_to(project_root)}:{number}")

    settings = Settings()
    auth_configured = bool(settings.auth_secret_key and len(settings.auth_secret_key.encode("utf-8")) >= 32)
    allowlist_configured = bool(settings.management_cidrs.strip())

    checks = [
        {
            "id": "sql_injection_review",
            "title": "SQL injection source review",
            "status": "review_required" if sql_review else "no_pattern_found",
            "evidence": sql_review[:20],
            "detail": "Heuristic check for f-string SQL execution. A match requires manual review; no payload was sent to a database.",
        },
        {
            "id": "xss_review",
            "title": "Cross-site scripting source review",
            "status": "review_required" if xss_review else "no_pattern_found",
            "evidence": xss_review[:20],
            "detail": "Heuristic check for raw HTML sinks in Flutter source. No browser payload was executed.",
        },
        {
            "id": "shell_execution_review",
            "title": "Shell command construction review",
            "status": "review_required" if shell_review else "no_pattern_found",
            "evidence": shell_review[:20],
            "detail": "Heuristic check for shell=True. No command was executed by this review.",
        },
        {
            "id": "login_brute_force_control",
            "title": "Login attempt throttling configuration",
            "status": "configured" if _MAX_FAILED_ATTEMPTS <= 5 and _WINDOW_SECONDS >= 600 else "review_required",
            "evidence": [f"{_MAX_FAILED_ATTEMPTS} attempts per {_WINDOW_SECONDS} seconds"],
            "detail": "This checks the local sign-in throttle settings. It does not try passwords against a device or account.",
        },
        {
            "id": "snmpv3_management_scope",
            "title": "SNMPv3 lab target scope",
            "status": "configured" if allowlist_configured else "not_configured",
            "evidence": [],
            "detail": "SNMPv3 polling is restricted to private literal IPs in TWINGUARD_MANAGEMENT_CIDRS.",
        },
        {
            "id": "application_session_key",
            "title": "Application session signing key",
            "status": "configured" if auth_configured else "not_configured",
            "evidence": [],
            "detail": "Local account sessions require TWINGUARD_AUTH_SECRET_KEY with at least 32 bytes.",
        },
        {
            "id": "blockchain_security",
            "title": "Blockchain contract security checks",
            "status": "not_configured",
            "evidence": [],
            "detail": "This repository has no Solidity/Web3 target. Configure an owned local chain or testnet contract before enabling contract analysis.",
        },
    ]
    return {
        "engine": "local_static_lab_review_v1",
        "scope": "TwinGuard Edge source and local configuration only",
        "network_requests_sent": False,
        "checks": checks,
        "summary": {
            "total": len(checks),
            "review_required": sum(item["status"] == "review_required" for item in checks),
            "not_configured": sum(item["status"] == "not_configured" for item in checks),
        },
        "limitation": "These checks are a non-invasive baseline, not a penetration test or proof that the system is secure.",
    }
