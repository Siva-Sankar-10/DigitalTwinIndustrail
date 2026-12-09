# TwinGuard Edge — Remote Management, Sandbox and Virtual Ports Update

## Added in this update

### 1. Allowlisted remote management

- Added a persistent remote-action queue tied to enrolled endpoint agents.
- Added administrator-key protected APIs to queue and inspect actions.
- Added agent-authenticated polling and result submission.
- The Windows agent polls for one action after each telemetry cycle (default interval: 60 seconds).
- Supported operations are deliberately read-only:
  - `refresh_inventory`
  - `collect_network_diagnostics`
  - `list_services` (Windows endpoints only)
  - `list_listening_ports`
- No shell, PowerShell, arbitrary command, file write, service restart, shutdown, firewall change or remote desktop operation is exposed.
- The administrator key is read from `TWINGUARD_ADMIN_API_KEY` in the process environment or project `.env`. It is never included in this source package.

### 2. Sandbox failure simulation

- Added persistent simulation records and API/UI for router failure, switch-uplink failure, host failure, DNS failure and an observed virtual service-port failure.
- Simulations operate on the selected network's actual saved device inventory.
- The simulator does not send packets, stop services, disable adapters, modify router/switch configuration or change the live network.
- Router/switch/DNS impacts are marked as potential where dependency/port evidence is not available.
- Switch downstream impact cannot be confirmed until managed-switch telemetry provides a real port-to-device map.
- Virtual-port failure simulation requires the selected port to appear in that endpoint's latest agent snapshot.

### 3. Virtual interface and listening-port inventory

- Endpoint telemetry now includes local network interfaces, link-up state, MTU, speed and address information.
- Virtual adapter classification covers common Hyper-V, VMware, VirtualBox, Docker, WSL, VPN/tunnel, bridge/veth and loopback naming patterns.
- Endpoint telemetry reports TCP LISTEN and UDP bound sockets, including PID and process name when available.
- The Flutter Virtual Interfaces & Ports page shows data from enrolled endpoints only.
- This is endpoint socket/interface visibility, not physical switch-port status. Physical switch ports require SNMP or vendor API integration.

## Important limitations and security boundaries

- Remote management is currently authenticated read-only diagnostics, not full remote desktop or unrestricted remote administration. Destructive/privileged actions require a separate approval workflow, RBAC, MFA, signed action policy and audit review before implementation.
- The sandbox is an application-level simulation model. It is not yet a disposable VM/container sandbox that executes untrusted binaries. Do not use it to run malware samples.
- Virtual interface classification is heuristic/name-based and can miss vendor-specific names or classify an unusual name incorrectly.
- Process and listening-port visibility requires an enrolled agent on the target endpoint. A network scan alone cannot discover remote PIDs or executable ownership.
- Backend APIs exposing endpoint details must remain bound to `127.0.0.1` until administrator authentication, authorization and transport security are deployed for remote access.
- The project does not yet collect SNMP physical port state or prove switch downstream relationships.

## Configuration on Windows

1. Back up the project and `data\\twinguard.db`.
2. Generate a new enrollment key and administrator key in PowerShell (run the command twice, once for each key):

   ```powershell
   python -c "import secrets; print(secrets.token_urlsafe(32))"
   ```

3. Put the generated values in the project-root `.env` file. Do not commit or share this file:

   ```dotenv
   TWINGUARD_ENROLLMENT_KEY=PASTE_NEW_ENROLLMENT_KEY_HERE
   TWINGUARD_ADMIN_API_KEY=PASTE_NEW_ADMIN_KEY_HERE
   ```

4. Rotate the enrollment key if an earlier value was ever shared. Existing agent tokens are separate and should not be pasted into chat.
5. Merge the `app`, `tests` and `frontend` folders into `C:\\Users\\shiva\\Documents\\TwinGuard_Edge`. Preserve the existing `.env`, `data\\twinguard.db`, `.venv` and DPAPI-protected agent credentials.
6. Restart the backend so the new tables are created:

   ```powershell
   Set-Location "C:\\Users\\shiva\\Documents\\TwinGuard_Edge"
   .\\.venv\\Scripts\\Activate.ps1
   python -m uvicorn app.main:app --host 127.0.0.1 --port 8765
   ```

7. In another terminal, rebuild the Flutter app:

   ```powershell
   Set-Location "C:\\Users\\shiva\\Documents\\TwinGuard_Edge\\frontend"
   flutter pub get
   flutter analyze
   flutter run -d chrome --dart-define=TWINGUARD_API_BASE_URL=http://127.0.0.1:8765/api/v1
   ```

8. Restart the endpoint agent on each enrolled endpoint so it sends the new virtual-interface/listening-port telemetry and polls for approved read-only actions.
9. Run backend tests from the project root:

   ```powershell
   python -m pytest -q
   ```

## API overview

- `POST /api/v1/remote/actions` — queue an allowlisted remote action (requires `X-Admin-Key`).
- `GET /api/v1/remote/actions` — view action status/results (requires `X-Admin-Key`).
- `GET /api/v1/endpoint/commands/poll` — agent polls using `X-Agent-ID` and Bearer token.
- `POST /api/v1/endpoint/commands/{action_id}/result` — agent submits action result.
- `GET /api/v1/endpoint/virtual-ports` — current virtual interface and listening-port observations from enrolled agents.
- `POST /api/v1/sandbox/simulations` — run a non-invasive failure simulation against a saved network.
- `GET /api/v1/sandbox/simulations` — read saved simulation history.

Keep the backend bound to localhost for this development release.


## Tailscale private mobile web access

See `TAILSCALE_MOBILE_SETUP.md` for complete setup. Flutter web now uses same-origin `/api/v1` when hosted by the FastAPI app; local Flutter development still defaults to `127.0.0.1:8765`. The FastAPI app serves `frontend/build/web` when present. `TAILSCALE_TRUST_IDENTITY_HEADERS=true` plus an exact `TAILSCALE_ADMIN_USERS` allowlist protects browser/API routes using the identity header injected by Tailscale Serve. Keep Uvicorn bound to `127.0.0.1`; use `tailscale serve --bg 8765`, never Funnel. Agent enrollment and telemetry retain their own credentials.
