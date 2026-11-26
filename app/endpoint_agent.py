import argparse
import ctypes
import json
import logging
import os
import platform
import socket
import sys
import time
from pathlib import Path
from urllib.parse import urlparse
from ctypes import wintypes

import httpx
import psutil

from app.services.endpoint_collector import collect_endpoint_snapshot


DEFAULT_SERVER = "http://127.0.0.1:8765"
DEFAULT_INTERVAL = 60
MAX_RETRIES = 5

logger = logging.getLogger("twinguard.agent")


class DATA_BLOB(ctypes.Structure):
    _fields_ = [
        ("cbData", wintypes.DWORD),
        ("pbData", ctypes.POINTER(ctypes.c_ubyte)),
    ]


def _dpapi(data: bytes, protect: bool) -> bytes:
    if os.name != "nt":
        raise RuntimeError("Credential protection requires Windows DPAPI.")

    crypt32 = ctypes.WinDLL("crypt32", use_last_error=True)
    kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)

    input_buffer = ctypes.create_string_buffer(data)
    input_blob = DATA_BLOB(
        len(data),
        ctypes.cast(input_buffer, ctypes.POINTER(ctypes.c_ubyte)),
    )
    output_blob = DATA_BLOB()

    flags = 0x01  # CRYPTPROTECT_UI_FORBIDDEN

    if protect:
        function = crypt32.CryptProtectData
        function.argtypes = [
            ctypes.POINTER(DATA_BLOB),
            wintypes.LPCWSTR,
            ctypes.c_void_p,
            ctypes.c_void_p,
            ctypes.c_void_p,
            wintypes.DWORD,
            ctypes.POINTER(DATA_BLOB),
        ]
        function.restype = wintypes.BOOL

        success = function(
            ctypes.byref(input_blob),
            "TwinGuard Edge Agent",
            None,
            None,
            None,
            flags,
            ctypes.byref(output_blob),
        )
    else:
        function = crypt32.CryptUnprotectData
        function.argtypes = [
            ctypes.POINTER(DATA_BLOB),
            ctypes.POINTER(wintypes.LPWSTR),
            ctypes.c_void_p,
            ctypes.c_void_p,
            ctypes.c_void_p,
            wintypes.DWORD,
            ctypes.POINTER(DATA_BLOB),
        ]
        function.restype = wintypes.BOOL

        success = function(
            ctypes.byref(input_blob),
            None,
            None,
            None,
            None,
            flags,
            ctypes.byref(output_blob),
        )

    if not success:
        raise ctypes.WinError(ctypes.get_last_error())

    try:
        return ctypes.string_at(output_blob.pbData, output_blob.cbData)
    finally:
        kernel32.LocalFree.argtypes = [ctypes.c_void_p]
        kernel32.LocalFree.restype = ctypes.c_void_p
        kernel32.LocalFree(ctypes.cast(output_blob.pbData, ctypes.c_void_p))


def credentials_path() -> Path:
    override = os.getenv("TWINGUARD_AGENT_CREDENTIALS_FILE")

    if override:
        return Path(override).expanduser()

    base = os.getenv("LOCALAPPDATA")

    if not base:
        base = str(Path.home() / "AppData" / "Local")

    return Path(base) / "TwinGuardEdge" / "agent.dat"


def save_credentials(credentials: dict) -> None:
    path = credentials_path()
    path.parent.mkdir(parents=True, exist_ok=True)

    raw = json.dumps(credentials, separators=(",", ":")).encode("utf-8")
    encrypted = _dpapi(raw, protect=True)

    temporary = path.with_suffix(".tmp")
    temporary.write_bytes(encrypted)
    os.replace(temporary, path)


def load_credentials() -> dict | None:
    path = credentials_path()

    if not path.exists():
        return None

    try:
        raw = _dpapi(path.read_bytes(), protect=False)
        credentials = json.loads(raw.decode("utf-8"))

        if not credentials.get("agent_id") or not credentials.get("token"):
            raise ValueError("Credential fields are missing.")

        return credentials
    except Exception as exc:
        raise RuntimeError(
            "Cannot read the saved agent credentials. "
            "They may belong to another Windows user or be damaged. "
            "Do not delete them until you have investigated."
        ) from exc


def validate_server_url(server: str) -> str:
    parsed = urlparse(server)

    if parsed.scheme not in {"http", "https"} or not parsed.hostname:
        raise ValueError("Server must be a valid HTTP or HTTPS URL.")

    local_hosts = {"127.0.0.1", "localhost", "::1"}

    if parsed.scheme == "http" and parsed.hostname.lower() not in local_hosts:
        raise ValueError(
            "Plain HTTP is permitted only for localhost. "
            "Use HTTPS for remote endpoints."
        )

    return server.rstrip("/")


def request_with_retry(
    client: httpx.Client,
    method: str,
    url: str,
    **kwargs,
) -> httpx.Response:
    for attempt in range(MAX_RETRIES):
        try:
            response = client.request(method, url, **kwargs)

            if response.status_code == 429 or response.status_code >= 500:
                if attempt == MAX_RETRIES - 1:
                    response.raise_for_status()

                delay = min(2 ** attempt, 30)
                logger.warning(
                    "Server temporarily unavailable; retrying in %s seconds.",
                    delay,
                )
                time.sleep(delay)
                continue

            response.raise_for_status()
            return response

        except httpx.RequestError:
            if attempt == MAX_RETRIES - 1:
                raise

            delay = min(2 ** attempt, 30)
            logger.warning(
                "Network request failed; retrying in %s seconds.",
                delay,
            )
            time.sleep(delay)

    raise RuntimeError("Request retry limit reached.")


def enroll(client: httpx.Client, server: str) -> dict:
    enrollment_key = os.getenv("TWINGUARD_ENROLLMENT_KEY")

    if not enrollment_key:
        raise RuntimeError(
            "TWINGUARD_ENROLLMENT_KEY is missing. "
            "Set it in the agent terminal before enrollment."
        )

    payload = {
        "hostname": socket.gethostname(),
        "operating_system": platform.system(),
        "os_release": platform.release(),
        "architecture": platform.machine(),
    }

    response = request_with_retry(
        client,
        "POST",
        f"{server}/api/v1/endpoint/enroll",
        headers={"X-Enrollment-Key": enrollment_key},
        json=payload,
    )

    credentials = response.json()

    if not credentials.get("agent_id") or not credentials.get("token"):
        raise RuntimeError("Enrollment response is incomplete.")

    if not credentials["token"].startswith("tge_"):
        raise RuntimeError("Enrollment returned an unexpected token format.")

    save_credentials(credentials)
    logger.info("Endpoint enrolled successfully. Agent ID: %s", credentials["agent_id"])

    return credentials


def send_snapshot(
    client: httpx.Client,
    server: str,
    credentials: dict,
) -> None:
    snapshot = collect_endpoint_snapshot(
        process_limit=200,
        connection_limit=500,
        hash_limit=20,
        max_file_bytes=50 * 1024 * 1024,
    )

    snapshot["collection_summary"]["errors"] = (
        snapshot["collection_summary"]["errors"][:20]
    )

    response = request_with_retry(
        client,
        "POST",
        f"{server}/api/v1/endpoint/telemetry",
        headers={
            "X-Agent-ID": credentials["agent_id"],
            "Authorization": f"Bearer {credentials['token']}",
        },
        json=snapshot,
    )

    result = response.json()

    logger.info(
        "Telemetry accepted: processes=%s connections=%s virtual_interfaces=%s listening_ports=%s",
        result.get("process_count"),
        result.get("connection_count"),
        len(snapshot.get("network_interfaces", [])),
        len(snapshot.get("listening_ports", [])),
    )
    return snapshot


def poll_remote_action(client: httpx.Client, server: str, credentials: dict):
    response = request_with_retry(
        client,
        "GET",
        f"{server}/api/v1/endpoint/commands/poll",
        headers={
            "X-Agent-ID": credentials["agent_id"],
            "Authorization": f"Bearer {credentials['token']}",
        },
    )
    return response.json().get("action")


def execute_remote_action(action: dict, snapshot: dict, client: httpx.Client, server: str, credentials: dict):
    """Execute only predefined, read-only operations. Never invokes a shell."""
    action_id = action.get("id")
    action_type = action.get("action_type")
    result = {}
    error = None
    try:
        if action_type == "refresh_inventory":
            fresh = send_snapshot(client, server, credentials)
            result = {"message": "Inventory refreshed", "collected_at": fresh.get("collected_at")}
        elif action_type == "collect_network_diagnostics":
            result = {
                "host": snapshot.get("host", {}),
                "resources": snapshot.get("resources", {}),
                "network_interfaces": snapshot.get("network_interfaces", []),
                "listening_ports": snapshot.get("listening_ports", []),
                "collected_at": snapshot.get("collected_at"),
            }
        elif action_type == "list_listening_ports":
            result = {"listening_ports": snapshot.get("listening_ports", []), "collected_at": snapshot.get("collected_at")}
        elif action_type == "list_services":
            if os.name != "nt":
                result = {"supported": False, "message": "Service inventory is currently implemented for Windows endpoints only."}
            else:
                services = []
                for service in psutil.win_service_iter():
                    try:
                        item = service.as_dict()
                        services.append({
                            "name": item.get("name"),
                            "display_name": item.get("display_name"),
                            "status": item.get("status"),
                            "start_type": item.get("start_type"),
                        })
                    except (psutil.Error, OSError):
                        continue
                    if len(services) >= 300:
                        break
                result = {"supported": True, "services": services}
        else:
            raise ValueError("Action is not in the agent allowlist")
    except Exception as exc:
        error = f"{type(exc).__name__}: remote action failed"

    request_with_retry(
        client,
        "POST",
        f"{server}/api/v1/endpoint/commands/{action_id}/result",
        headers={
            "X-Agent-ID": credentials["agent_id"],
            "Authorization": f"Bearer {credentials['token']}",
        },
        json={"result": result, "error": error},
    )
    logger.info("Remote action %s completed with status %s", action_type, "failed" if error else "completed")


def run_agent(server: str, interval: int, once: bool) -> None:
    server = validate_server_url(server)

    with httpx.Client(
        timeout=httpx.Timeout(10.0),
        follow_redirects=False,
        trust_env=False,
    ) as client:
        credentials = load_credentials()

        if credentials is None:
            credentials = enroll(client, server)

        logger.info("TwinGuard Windows agent started.")

        while True:
            try:
                snapshot = send_snapshot(client, server, credentials)
                action = poll_remote_action(client, server, credentials)
                if action:
                    execute_remote_action(action, snapshot, client, server, credentials)
            except httpx.HTTPStatusError as exc:
                logger.error(
                    "Server rejected the request with HTTP %s. "
                    "Check credentials and telemetry validation.",
                    exc.response.status_code,
                )
                raise
            except (httpx.RequestError, RuntimeError, OSError) as exc:
                logger.error("Telemetry cycle failed: %s", type(exc).__name__)

            if once:
                break

            logger.info("Next collection in %s seconds.", interval)
            time.sleep(interval)

        logger.info("TwinGuard Windows agent stopped.")


def main() -> int:
    parser = argparse.ArgumentParser(
        description="TwinGuard Edge Windows endpoint agent"
    )
    parser.add_argument(
        "--server",
        default=os.getenv("TWINGUARD_API_URL", DEFAULT_SERVER),
    )
    parser.add_argument(
        "--interval",
        type=int,
        default=DEFAULT_INTERVAL,
    )
    parser.add_argument(
        "--once",
        action="store_true",
        help="Collect and send one snapshot, then exit.",
    )

    args = parser.parse_args()

    if not 10 <= args.interval <= 3600:
        parser.error("--interval must be between 10 and 3600 seconds.")

    logging.basicConfig(
        level=logging.INFO,
        format="%(asctime)s %(levelname)s %(name)s: %(message)s",
    )

    try:
        run_agent(args.server, args.interval, args.once)
        return 0
    except KeyboardInterrupt:
        logger.info("Agent interrupted by user.")
        return 0
    except Exception as exc:
        logger.error("Agent stopped: %s", type(exc).__name__)
        return 1


if __name__ == "__main__":
    sys.exit(main())
