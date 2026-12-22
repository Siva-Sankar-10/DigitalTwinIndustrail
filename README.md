# TwinGuard Edge

TwinGuard Edge is a local-first network visibility and security monitoring platform. It combines a Flutter client with a Python FastAPI backend and a SQLite database to discover networks, maintain device inventory, review security findings, inspect enrolled endpoint telemetry, and perform a limited set of allowlisted remote diagnostics.

> **Scope:** TwinGuard Edge is intended for networks and endpoints that you own or are explicitly authorized to monitor. It is not an unrestricted remote administration tool.

## Main capabilities

- Local network interface discovery and bounded IPv4 device discovery.
- Persistent network and device inventory with network-specific history.
- Device identity reconciliation using observed network identifiers.
- Network topology visualization based on stored device and interface evidence.
- Security findings and transparent rules-based device risk triage.
- Endpoint agent enrollment and authenticated telemetry collection.
- Endpoint network-interface and listening-port inventory.
- Queued, allowlisted, read-only remote diagnostics.
- Non-disruptive network failure simulations.
- Host interface bandwidth sampling and historical measurements.
- Flutter web and Android-oriented client support.

## Planned distributed-network expansion

The distributed monitoring, trust-management, Tailscale event delivery, traffic detection and network digital-twin expansion is being designed and delivered in phases. The architecture document is a design baseline, not a claim that those capabilities are already implemented.

- [Distributed Network Intelligence Architecture](docs/DISTRIBUTED_NETWORK_INTELLIGENCE.md)

The planned architecture uses local SQLite for edge resilience and PostgreSQL as the central system of record. Redis, TimescaleDB, Supabase, Firebase and object storage are optional integrations with specific responsibilities; they are not all required at once.

## Architecture

| Layer | Technology | Responsibility |
|---|---|---|
| Client | Flutter / Dart | Dashboard, network views, security views, endpoint tools and settings |
| API | Python / FastAPI | REST endpoints, discovery orchestration and application services |
| Local data | SQLite / SQLAlchemy | Local inventory, observations, endpoint snapshots, actions and samples |
| Central data (planned) | PostgreSQL | Multi-site canonical inventory, trust decisions, alerts and audit records |
| Edge | Python monitoring/endpoint agents | Authenticated telemetry and allowlisted diagnostics |
| Private connectivity | Tailscale (optional) | Private remote access and identity-aware access when configured |

The primary source directories are:

- `app/` — backend application, API routes, models, services and configuration.
- `frontend/` — Flutter client.
- `tests/` — backend automated tests.
- `docs/` — architecture, project status, API, security and development documentation.

The repository also contains a separate `TwinGuard_Edge_L3Lab/` project snapshot. Do not mix its files with the root `app/` and `frontend/` project unless intentionally working on that separate snapshot.

## Documentation

- [Project status and implemented capabilities](docs/PROJECT_STATUS.md)
- [API reference](docs/API_REFERENCE.md)
- [Development and local setup](docs/DEVELOPMENT_GUIDE.md)
- [Security model and limitations](docs/SECURITY_AND_LIMITATIONS.md)
- [Login-free application access model](docs/ACCESS_MODEL.md)
- [Deployment architecture](docs/architecture.md)
- [Distributed Network Intelligence Architecture](docs/DISTRIBUTED_NETWORK_INTELLIGENCE.md)
- [Remote management, sandbox and virtual ports notes](INTEGRATION_NOTES.md)
- [Enterprise monitoring and security update notes](TwinGuard_Enterprise_Monitoring_Update_Notes.md)
- [Tailscale mobile setup](TAILSCALE_MOBILE_SETUP.md)
- [Backend scan hardening notes](BACKEND_SCAN_FIX_NOTES.md)

## Local development

### Backend

From the repository root in PowerShell:

```powershell
..venvScriptsActivate.ps1
python -m uvicorn app.main:app --host 127.0.0.1 --port 8765
```

The API health endpoint is:

```text
http://127.0.0.1:8765/health
```

### Flutter frontend

In a second PowerShell terminal:

```powershell
Set-Location .\frontend
flutter pub get
flutter analyze
flutter test
flutter run -d chrome --dart-define=TWINGUARD_API_BASE_URL=http://127.0.0.1:8765/api/v1
```

For a same-origin production web deployment, build the Flutter web client and let the backend serve `frontend/build/web`:

```powershell
flutter build web --release
```

See [Development and local setup](docs/DEVELOPMENT_GUIDE.md) before deploying or enabling remote access.

## Current boundaries

- Automatic discovery is bounded to eligible private IPv4 networks up to a /20 (4,094 usable host addresses).
- ICMP filtering can hide devices; no ping response is not proof that a device is offline.
- The risk assessment is a transparent rules-based triage score, not a trained machine-learning model or breach probability.
- Sandbox scenarios model expected impact; they do not disrupt live equipment.
- Remote actions are allowlisted read-only diagnostics, not shell access or remote desktop.
- Endpoint process and socket ownership data requires an enrolled endpoint agent.
- Physical switch-port state and confirmed downstream topology require managed-switch telemetry; they are not currently provided by the application.

## Project status

See [docs/PROJECT_STATUS.md](docs/PROJECT_STATUS.md) for the current implementation summary and known validation items.
