# TwinGuard Edge — Login-Free Application Access

## User-interface behavior

Both Flutter entry points open the application shell directly:

- Root application: `frontend/lib/main.dart` opens `AppShell` directly.
- Layer 3 lab snapshot: `TwinGuard_Edge_L3Lab/frontend/lib/main.dart` opens `AppShell` directly.

The nested Layer 3 lab snapshot no longer displays the username/password login page or the session/logout bar. The backend URL can be changed from **More → Settings → Backend connection**.

The older `AuthGate` widget is retained as a compatibility wrapper and now displays the application shell directly. It does not render a sign-in form.

## Backend access rules

Removing the interactive login page does not mean every API request is accepted from every network.

### Root application

The root backend has no per-user login dependency on its application routers. Its optional Tailscale identity middleware remains controlled by `TAILSCALE_TRUST_IDENTITY_HEADERS`. Endpoint-agent enrollment and telemetry continue to use their own credentials.

### Layer 3 lab snapshot

The nested backend supports three operator-access paths:

1. **Local development browser:** When `APP_ENV` is `development` or `dev`, a request from a loopback client is accepted only when its HTTP Origin or Referer is an HTTP localhost/loopback address.
2. **Configured lab subnet:** In development mode, a private client address is accepted only when it belongs to a CIDR listed in `TWINGUARD_MANAGEMENT_CIDRS`. The `Start-TwinGuardPhoneLab.ps1` launcher derives the host's active private subnet and passes that subnet to the backend process, allowing a phone on the same lab Wi-Fi to connect without an account login.
3. **Tailscale identity:** When `TAILSCALE_TRUST_IDENTITY_HEADERS=true`, an allowlisted `Tailscale-User-Login` identity is treated as an administrator.
4. **Legacy bearer session:** The existing user-authentication API and bearer-session validation remain available for compatibility. The Flutter application no longer presents a login form.

The local-browser and configured-subnet exceptions are not active in production. The subnet exception is limited to the explicitly configured private CIDR; it does not grant access to arbitrary private networks. A request without a valid local development context, allowlisted Tailscale identity, or legacy bearer session remains denied by the nested backend.

## Endpoint-agent authentication remains enabled

Endpoint agents are separate from interactive application users. The following controls remain unchanged:

- Enrollment requires the configured `TWINGUARD_ENROLLMENT_KEY`.
- Enrolled agents use their individual bearer tokens.
- Telemetry and command polling/results remain authenticated.
- The backend stores a hash of each issued agent token.

Do not remove these controls to make the dashboard login-free.

## Deployment requirements

- Keep the backend loopback-bound when trusting Tailscale Serve identity headers.
- For private remote access, use the intended Tailscale Serve configuration and an explicit identity allowlist.
- Do not expose the nested backend directly to the public internet.
- Do not set `APP_ENV=development` on a publicly reachable deployment.
- The nested Layer 3 lab screens expose administrator controls in the UI; the backend remains responsible for enforcing access.
- The root backend does not provide the same per-user authorization layer as the nested Layer 3 lab snapshot. Restrict network reachability accordingly.

## Verification checklist

1. Launch the root Flutter app and confirm that it opens directly to the dashboard.
2. Launch the nested Layer 3 lab Flutter app and confirm that it opens directly to the dashboard.
3. Confirm that no login form or logout bar appears.
4. Open **More → Settings → Backend connection** in the nested app and verify that a reachable backend URL can be saved.
5. Start the phone lab backend with `Start-TwinGuardPhoneLab.ps1`; verify that a phone on the same Wi-Fi can load protected dashboard APIs.
6. Verify that a private client outside the configured management CIDR is denied.
7. With Tailscale identity mode enabled, verify access using an allowlisted identity.
8. Verify that an untrusted remote client is still denied.
9. Verify that endpoint enrollment and agent telemetry still require their agent credentials.
