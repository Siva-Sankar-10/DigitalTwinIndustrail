# TwinGuard Edge — private mobile access with Tailscale

This setup serves the Flutter Web dashboard and FastAPI backend from one private HTTPS origin. It is designed for a phone browser/PWA and does not expose the application to the public internet.

## Security model

- Install and sign in to Tailscale on the Windows host and the Android/iPhone. Use the same tailnet.
- Use Tailscale Serve, **not Funnel**. Serve is tailnet-only; Funnel makes a service public.
- FastAPI listens only on `127.0.0.1:8765`. Do not bind it to `0.0.0.0` for this setup.
- Tailscale Serve adds `Tailscale-User-Login`; TwinGuard accepts browser/API access only for the exact login(s) in `TAILSCALE_ADMIN_USERS`.
- Endpoint agent enrollment, telemetry and command polling/results keep their own enrollment-key or per-agent token authentication.
- The old admin API key remains a local development fallback for protected remote-action routes when Tailscale identity mode is disabled.

## 1. Configure the Windows host

In the project-root `.env`, add these settings. Preserve the existing enrollment and admin secrets.

```dotenv
TAILSCALE_ENABLED=true
TAILSCALE_TRUST_IDENTITY_HEADERS=true
TAILSCALE_ADMIN_USERS=your-login-email@example.com
```

Use the exact account login shown in the Tailscale admin console. For multiple administrators, separate emails with commas. Do not put quotes around the comma-separated list.

Keep the backend bound to localhost:

```powershell
Set-Location "C:\Users\shiva\Documents\TwinGuard_Edge"
.\.venv\Scripts\Activate.ps1
python -m uvicorn app.main:app --host 127.0.0.1 --port 8765
```

## 2. Build the web frontend

Open a second PowerShell terminal:

```powershell
Set-Location "C:\Users\shiva\Documents\TwinGuard_Edge\frontend"
flutter pub get
flutter analyze
flutter build web --release
```

The backend serves `frontend\build\web` from the same origin as `/api/v1`. Do not pass a localhost API URL when building this hosted web version.

Restart the backend after the build so it detects the generated web directory.

## 3. Enable Tailscale HTTPS and Serve

1. Install Tailscale on Windows and sign in.
2. In the Tailscale admin console, enable MagicDNS and HTTPS certificates for the tailnet. Tailscale Serve requires HTTPS certificates.
3. Open an elevated PowerShell only if Tailscale prompts for it, then run:

```powershell
tailscale status
tailscale serve --bg 8765
tailscale serve status
```

Copy the HTTPS `*.ts.net` URL printed by Serve. The `--bg` option keeps Serve active after the terminal closes.

## 4. Connect your phone

1. Install the official Tailscale app on your phone.
2. Sign in to the same tailnet and connect it.
3. Open the HTTPS `*.ts.net` URL from step 3 in your phone browser.
4. Confirm the TwinGuard dashboard loads and open **Remote Access**.
5. Leave the Administrator API key field empty. The allowlisted Tailscale identity should authenticate the page automatically.
6. Optionally use the browser's **Add to Home Screen** / **Install app** feature for an app-like launcher.

## 5. Optional native Android build

If you later install a native Flutter APK rather than using the mobile browser/PWA, build it with the exact Serve URL:

```powershell
flutter build apk --release --dart-define=TWINGUARD_API_BASE_URL=https://YOUR-HOST.YOUR-TAILNET.ts.net/api/v1
```

The Tailscale Android app must be connected on the phone. Rebuild the APK if the Serve hostname changes.

## 6. Verify and troubleshoot

On the Windows host:

```powershell
Invoke-RestMethod http://127.0.0.1:8765/health
tailscale serve status
```

- `401 An allowlisted Tailscale identity is required`: confirm the phone is connected to the correct tailnet and `TAILSCALE_ADMIN_USERS` exactly matches the Tailscale login email; restart Uvicorn after `.env` changes.
- Phone cannot load the page: check `tailscale status`, Windows sleep settings, Uvicorn status, and `tailscale serve status`.
- `404` or API JSON instead of dashboard: run `flutter build web --release` and confirm `frontend\build\web\index.html` exists, then restart Uvicorn.
- API calls to `127.0.0.1` from a phone are incorrect; hosted web builds use same-origin `/api/v1`.

## 7. Stop sharing

```powershell
tailscale serve off
```

This stops the private web proxy. It does not stop the backend process.

## Operational limitations

- Your Windows laptop must be powered on, awake, connected to the internet and connected to Tailscale.
- Tailscale provides private connectivity and identity; it does not install the TwinGuard endpoint agent or make unsupported remote actions possible.
- Current remote actions remain read-only and allowlisted. They are queued and normally execute on the agent's next polling cycle.
- Do not enable Tailscale identity-header trust if you later expose the backend directly on the LAN/public internet. Tailscale Serve identity headers are trusted only because the upstream is loopback-only.
- Do not use `tailscale funnel` for this management dashboard.

## 8. Diagnose 401 responses safely

The application exposes `GET /api/v1/auth/status`. It returns only booleans and never returns the Tailscale login value or either API secret.

From a device connected to the tailnet, open:

`https://YOUR-HOST.YOUR-TAILNET.ts.net/api/v1/auth/status`

Interpret the response:

- `tailscale_identity_mode: false`: the backend did not load `TAILSCALE_TRUST_IDENTITY_HEADERS=true`; check that the setting is in the project-root `.env`, then restart Uvicorn.
- `identity_header_present: false`: the request did not arrive with a Tailscale Serve user identity. Confirm the phone is connected to the same tailnet, use the Serve HTTPS URL (not a direct IP/port or Funnel URL), and confirm the phone is a user-owned device rather than a tagged node.
- `admin_allowlist_configured: false`: `TAILSCALE_ADMIN_USERS` is empty or not loaded.
- `identity_header_present: true` and `identity_authorized: false`: the allowlist email does not exactly match the Tailscale login. Copy the login email shown in the Tailscale admin console into `TAILSCALE_ADMIN_USERS`, then restart Uvicorn.
- All four identity checks true: retry the dashboard. If API requests still return 401, capture the exact failing endpoint and response body; do not share secrets.

The diagnostic endpoint is exempt from the identity guard only so the administrator can identify the cause of a failed login. Keep Uvicorn bound to `127.0.0.1` and use Tailscale Serve, not Funnel.
