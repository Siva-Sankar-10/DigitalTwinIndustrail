# TwinGuard Edge — Project Status

## 1. Purpose

TwinGuard Edge is a local-first network visibility and security monitoring application. Its goal is to help an authorized operator discover local networks, maintain a persistent device inventory, review security evidence, inspect telemetry from enrolled endpoints, and perform a small set of controlled diagnostic operations.

The application is built as a Flutter client backed by a Python FastAPI service and SQLite database.

## 2. Technology stack

- **Frontend:** Flutter and Dart; web client and Android-oriented client support.
- **Backend:** Python, FastAPI and Uvicorn.
- **Database:** SQLite through SQLAlchemy.
- **Endpoint collection:** Python endpoint agent with enrollment and per-agent credentials.
- **Private remote connectivity:** Optional Tailscale Serve and Tailscale identity-header integration.
- **Testing:** pytest for backend tests; Flutter analyzer and widget tests for the client.

## 3. Implemented capabilities

### 3.1 Network discovery

- Detects eligible local private IPv4 interfaces.
- Reads Wi-Fi SSID information where the operating system exposes it.
- Builds a network identity from Wi-Fi SSID and CIDR, Ethernet CIDR and MAC address, or a subnet fallback.
- Performs bounded ICMP discovery and reads the local ARP table for device observations.
- Records scan metadata, including interface, subnet, targets and scan result information.
- Excludes common Hyper-V virtual adapters from the physical-network discovery path.
- Limits automatic scanning to a /20 network (4,094 usable IPv4 host addresses).
- Processes scan targets in batches and bounds concurrent ping subprocesses.

### 3.2 Persistent network and device inventory

- Stores network records and their interface information.
- Stores devices, device interfaces and device observations.
- Supports network-specific device listing through the `network_id` query parameter.
- Reconciles repeated device observations using available identifiers such as MAC addresses.
- Flags identity collisions for review instead of silently merging conflicting devices.
- Preserves historical network and device records when a network disconnects.
- Distinguishes a positive discovery observation from a manual observation; manual observation alone must not claim that a device is currently reachable.

### 3.3 Network-specific dashboard filtering

The Flutter dashboard loads network records, identifies networks whose backend `connected_now` field is true, and requests devices for each connected network using `network_id`.

Expected behavior:

1. Devices associated with a currently connected network are shown.
2. Devices associated only with disconnected networks are hidden from the current dashboard view.
3. Historical records are retained in the database.
4. Reconnecting to a previously known network makes its associated records available again.
5. Multiple connected networks can be represented at the same time.

The `connected_now` field describes detected network connectivity. It is not proof that every device in the network inventory is individually reachable at that moment. Live switching between multiple physical networks should be verified on the target Windows host.

### 3.4 Network topology

- Provides a network-scoped topology endpoint.
- Builds topology nodes from saved network, gateway, device and interface records.
- Includes relationships supported by stored evidence.
- Avoids treating an inferred or configured relationship as a confirmed physical switch connection.

### 3.5 Security findings and risk triage

- Exposes stored security findings.
- Evaluates endpoint snapshot evidence and device context.
- Provides a transparent weighted-rules risk assessment baseline.
- Uses factors such as unestablished trust, new device identity and evidence from enrolled endpoint snapshots.

**Important:** The current risk assessment is not a trained Random Forest, not a calibrated breach probability, and not proof of compromise. A supervised model requires a reviewed labelled dataset and time-separated validation.

### 3.6 Endpoint security and telemetry

- Supports endpoint enrollment using a configured enrollment key.
- Issues a per-agent token at enrollment; the token is stored as a hash by the backend.
- Authenticates endpoint telemetry using the agent ID and bearer token.
- Validates and stores the latest endpoint snapshot.
- Records endpoint identity, operating-system information and last-seen time.
- Exposes agent inventory and snapshot data to authorized application operators.
- Supports agent command polling and result submission using the per-agent credential.

Endpoint agent authentication is separate from interactive application access. Removing an application login screen must not remove enrollment-key checks or agent bearer-token validation.

### 3.7 Virtual interfaces and listening ports

Endpoint telemetry can report:
- Network interface names and addresses.
- Interface link state, MTU and speed where available.
- Virtual-interface classification.
- TCP listening sockets and UDP bound sockets.
- Process identifiers and process names when the operating system exposes them.

The Flutter virtual-port view is based on enrolled endpoint telemetry. It is not a physical switch-port inventory. Hyper-V virtual adapters are excluded from selected views using name-based classification.

### 3.8 Allowlisted remote management

The application provides a persistent remote-action queue associated with enrolled endpoint agents.

Current allowlisted operations:
- `refresh_inventory`
- `collect_network_diagnostics`
- `list_services` (Windows endpoints)
- `list_listening_ports`

The agent polls for queued work and submits a result. The default agent check-in interval documented for the current integration is approximately 60 seconds.

The API does not expose arbitrary shell execution, arbitrary PowerShell, file writes, service restarts, shutdown, firewall changes or remote desktop.

### 3.9 Sandbox failure simulations

The sandbox stores and displays modelled scenarios such as:
- Router or gateway failure.
- Switch uplink failure.
- Endpoint or host failure.
- DNS resolver failure.
- Observed listening-service port failure.

The simulator uses saved inventory and available endpoint evidence to describe potential impact, symptoms, checks and recovery guidance. It does not send attack traffic, disable adapters, stop services or change live network equipment.

Potential downstream impact must not be described as confirmed unless the required dependency or managed-switch evidence exists.

### 3.10 Network bandwidth monitoring

- Samples operating-system network byte counters for an eligible active private IPv4 interface.
- Calculates interface download and upload throughput from counter deltas.
- Persists samples periodically.
- Retains a bounded history per interface.

These measurements are interface throughput, not an ISP speed-test result. They may include LAN and internet traffic.

### 3.11 Flutter application interface

The root Flutter application includes:
- Dashboard.
- Network monitoring.
- Security overview.
- Device inventory.
- Network topology.
- Monitoring overview.
- Endpoint security.
- Virtual ports.
- Sandbox simulations.
- Remote management.
- Settings, appearance and application manual.

Both Flutter entry points now open the application shell directly without an interactive login page. The nested `TwinGuard_Edge_L3Lab/` snapshot also removes the session/logout bar and moves backend URL configuration into Settings. Its backend permits local development-browser access only from loopback in development mode, or an allowlisted Tailscale identity when configured; legacy bearer-session support remains available. Endpoint-agent enrollment and per-agent token authentication remain enabled. See [Login-Free Application Access](ACCESS_MODEL.md).

## 4. Backend API groups

The backend currently registers routes for:
- System health and system information.
- Networks and devices.
- Local network discovery and connection checks.
- Network topology.
- Security findings and risk assessments.
- Endpoint enrollment, telemetry, agents, snapshots, virtual ports and command exchange.
- Remote action creation and history.
- Sandbox simulations.
- Bandwidth monitoring.

See [API Reference](API_REFERENCE.md) for the endpoint inventory.

## 5. Database entities and persistence

The SQLAlchemy model layer includes network, device, interface and observation records, endpoint agents and snapshots, remote actions, sandbox simulations and bandwidth samples.

The configured default SQLite URL is `sqlite:///./data/twinguard.db`. Keep the existing database when updating the application. Do not delete history as a substitute for filtering current network views.

## 6. Repository and source layout

- `app/main.py` — FastAPI application, lifespan, middleware, route registration and Flutter web serving.
- `app/api/routes/` — REST API route modules.
- `app/core/` — configuration, authentication helpers and logging.
- `app/models/` — SQLAlchemy data models.
- `app/services/` — discovery, device identity, monitoring and security logic.
- `frontend/lib/main.dart` — Flutter application entry point.
- `frontend/lib/app/app_shell.dart` — primary navigation and page selection.
- `frontend/lib/features/` — feature pages.
- `frontend/lib/services/` — API clients.
- `tests/` — backend automated tests.

The repository also contains `TwinGuard_Edge_L3Lab/`, a separate nested project snapshot. The root project and nested snapshot have different frontend authentication and backend routing arrangements. Make changes only in the intended project copy.

## 7. Validation history and current status

The repository contains backend tests for device APIs, discovery, identity reconciliation, endpoint enrollment and telemetry, remote management, sandbox simulation, security detection and system behavior.

Previously recorded scan-hardening verification includes Python compilation and a five-test backend subset. The network-specific dashboard filtering change was previously checked with Flutter tests and static analysis; the reported result at that time was four widget tests passing and no analyzer issues.

Those historical results do not certify the current checkout or a live multi-network environment. A real Network A → Network B → Network A switching test is still needed to validate backend network detection and historical device visibility end to end.

A Flutter dependency-resolution issue was observed locally on 22 December 2026: analyzer output could not resolve `package:http`, `package:flutter_lints` and `addTearDown`. The cause was not yet confirmed. Do not treat this as a source-code defect or claim the web build is currently passing until package resolution and a fresh build have been verified.

## 8. Next validation priorities

1. Resolve the local Flutter package configuration issue and rerun `flutter pub get`, `flutter analyze`, `flutter test` and `flutter run -d chrome`.
2. Verify network switching against two real authorized networks.
3. Verify endpoint enrollment and telemetry with a test agent.
4. Verify remote action queue, agent polling and result submission.
5. Verify that sandbox scenarios remain model-only.
6. Verify deployment access boundaries before enabling Tailscale identity trust.
