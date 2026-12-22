# TwinGuard Edge — Development Guide

## 1. Prerequisites

- Windows 11 development host.
- Python version compatible with the backend dependencies (Python 3.12 is the documented primary environment).
- Git.
- Flutter SDK and its bundled Dart SDK.
- Chrome for Flutter web development.
- Android SDK for Android builds.
- A virtual environment for Python dependencies.

## 2. Project locations

The active root project uses:

- Backend: repository-root `app/`.
- Flutter client: repository-root `frontend/`.
- Tests: repository-root `tests/`.
- Default SQLite database: `data/twinguard.db`.

The repository also contains a separate nested `TwinGuard_Edge_L3Lab/` snapshot. Do not copy its files over the root project without checking which application version is intended.

## 3. Backend setup

From the repository root in PowerShell:

```powershell
python -m venv .venv
.\.venv\Scripts\Activate.ps1
python -m pip install --upgrade pip
pip install -r requirements.txt
```

Create a local `.env` file only when required by the selected deployment configuration. Never commit real secrets.

Start the backend:

```powershell
.\.venv\Scripts\Activate.ps1
python -m uvicorn app.main:app --host 127.0.0.1 --port 8765
```

Check health:

```powershell
Invoke-RestMethod http://127.0.0.1:8765/health
```

## 4. Login-free phone lab access

The nested `TwinGuard_Edge_L3Lab` project includes a PowerShell launcher for phone testing:

```powershell
.\Start-TwinGuardPhoneLab.ps1
```

The launcher selects an active private IPv4 interface, starts the backend on that host address at port 8765, and passes the detected interface CIDR through `TWINGUARD_MANAGEMENT_CIDRS`. In development mode, the backend accepts operator requests from that configured private subnet without an interactive account login. The phone and host must be on the same trusted Wi-Fi network.

After the backend starts, open **More → Settings → Backend connection** in the nested Flutter app and enter the backend address printed by the launcher (without `/api/v1`). The app checks `/api/v1/auth/status` before saving the address.

This is a development/lab convenience, not production authentication. Do not expose the development backend to untrusted networks. Production remote access should use the configured Tailscale identity allowlist.

## 5. Flutter setup

Open a second PowerShell terminal:

```powershell
Set-Location .\frontend
flutter pub get
flutter analyze
flutter test
flutter run -d chrome --dart-define=TWINGUARD_API_BASE_URL=http://127.0.0.1:8765/api/v1
```

If package imports cannot be resolved, inspect the output of `flutter pub get` and the generated `.dart_tool/package_config.json` before editing source files or adding dependencies.

For a release web build:

```powershell
flutter build web --release
```

The backend serves `frontend/build/web` from the same origin when the release build exists. Restart the backend after producing a new web build.

## 6. Configuration

The backend reads settings from environment variables and the project-root `.env` file. Relevant settings include:

| Setting | Purpose |
|---|---|
| `APP_ENV` | Runtime environment label; development is the default. |
| `DATABASE_URL` | SQLAlchemy database URL; default is local SQLite. |
| `MONITORING_MODE` | Monitoring mode label. |
| `TAILSCALE_ENABLED` | Tailscale integration status flag. |
| `TAILSCALE_TRUST_IDENTITY_HEADERS` | Enables trust of Tailscale Serve identity headers in the API middleware. |
| `TAILSCALE_ADMIN_USERS` | Comma-separated allowlist of Tailscale login identities. |
| `TWINGUARD_ENROLLMENT_KEY` | Shared secret used to enroll endpoint agents. |
| `TWINGUARD_ADMIN_API_KEY` | Administrator key accepted by protected management APIs. |

Keep `.env`, database files and endpoint credentials out of Git. Use `.env.example` for safe placeholders only.

## 7. Backend tests

From the repository root:

```powershell
.\.venv\Scripts\Activate.ps1
python -m pytest -q
```

Useful focused test modules include:

- `tests/test_device_api.py`
- `tests/test_device_identity.py`
- `tests/test_discovery_api.py`
- `tests/test_endpoint_api.py`
- `tests/test_endpoint_collector.py`
- `tests/test_remote_sandbox.py`
- `tests/test_security_detection.py`
- `tests/test_monitoring_security_updates.py`
- `tests/test_network_discovery_scaling.py`
- `tests/test_system.py`

## 8. Flutter checks

From `frontend/`:

```powershell
flutter analyze
flutter test
flutter build web --release
```

A successful analyzer or widget test run does not replace live integration checks. In particular, network switching, endpoint enrollment and remote agent polling require an appropriate test environment.

## 9. Git workflow

Before making changes:

```powershell
git status
git branch --show-current
git log -5 --oneline
```

After making changes:

```powershell
git diff --check
git diff --stat
git diff
```

Run the relevant tests before committing. Avoid force-pushing or rewriting shared history unless there is a specific, reviewed reason.

The network-specific dashboard filtering change was committed on branch `feature/twinguard-edge-2.0` as:

`3edb948 — Fix dashboard device filtering by connected networks`

## 10. Known troubleshooting note

A local Flutter run on 22 December 2026 reported unresolved package URIs for `http` and `flutter_lints`, and an unresolved `addTearDown` symbol. The installed Flutter and Dart versions were both 3.44.3 / 3.12.2 from `C:\Users\shiva\flutter`, and the package names appeared in the lockfile and generated package configuration. The exact cause had not yet been established.

Do not edit Flutter SDK source files or add arbitrary dependencies as a first response. Capture the full `flutter pub get` output and verify the configured package directories first.

## 11. Operational precautions

- Preserve `data/twinguard.db` when updating source.
- Preserve the local `.env` file and rotate credentials if they may have been exposed.
- Keep the backend bound to `127.0.0.1` when using Tailscale Serve identity-header trust.
- Do not use Tailscale Funnel for the management dashboard.
- Test remote operations only against endpoints you own or are authorized to manage.
