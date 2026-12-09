# Secure lab setup

This copy has its own SQLite database and does not include the original `.env`
or `data` directory. Do not point it at the original database.

## 1. Configure the lab host

Copy `.env.example` to `.env`, then replace all placeholder values. Generate a
different random value for each application key:

```powershell
python -c "import secrets; print(secrets.token_urlsafe(48))"
```

Set the output locally as `TWINGUARD_AUTH_SECRET_KEY`,
`TWINGUARD_ADMIN_API_KEY`, and `TWINGUARD_ENROLLMENT_KEY`. Set
`TWINGUARD_MANAGEMENT_CIDRS` to the exact private management subnet used by the
lab. Do not use a broad range unless it is deliberately isolated.

For each SNMPv3 authPriv profile, set the two named environment variables to
the device's read-only authentication and privacy passphrases. PySNMP requires
each passphrase to be 8–32 octets. The Flutter page accepts the variable names,
not the secret values.

## 2. Install and initialize

From this folder, install `requirements.txt`, then create the first account:

```powershell
python -m app.create_user labadmin admin
```

Use a unique password of at least 12 characters. Add users with roles `viewer`,
`analyst`, `network_admin`, or `admin` by running the same command with the
chosen username and role.

For a phone on the same private Wi-Fi, set `HOST=0.0.0.0` in the lab host's
`.env` and start the backend with the phone-lab launcher. Keep the Windows
firewall scoped to the private network profile and TCP port 8765. Do not expose
this development backend to the public internet. On the phone, install the APK
and enter the lab computer's private IPv4 address (for example,
`http://192.168.1.20:8765`) in the Backend server field on the sign-in page.
The Android emulator can use its default `10.0.2.2` address.

For host-only development, the backend can still run on loopback:

```powershell
python -m uvicorn app.main:app --host 127.0.0.1 --port 8765
```

The local Flutter development build should use
`http://127.0.0.1:8765/api/v1`.

## 3. Add SNMPv3 devices

To explore the Layer 3 inventory and failure-simulation UI before lab hardware
is available, use **More → Layer 3 devices → Add local mock switch**. This
adds a fixed fixture with sample interfaces/routes; it performs no network
request and cannot be polled as a real SNMP device. You can use it to create
and review simulation records.

1. Enable SNMPv3 USM `authPriv` on a lab switch/router and create a read-only
   view restricted to the required system, interface, and IP-MIB OIDs.
2. Keep UDP/161 reachable only from the TwinGuard lab host over the management
   network.
3. In **More → Layer 3 devices**, enter the private literal IP, SNMPv3 username,
   and the two environment-variable names configured on the backend.
4. Poll the device. The service reads system identity, interface state, IPv4 routes, and LLDP neighbor evidence with a 30-second total deadline and bounded table walks. It does not issue SNMP SET operations.
5. To find devices on an authorized segment, enter its exact private CIDR and choose **Discover allowlisted subnet**. The backend checks that the range is contained in `TWINGUARD_MANAGEMENT_CIDRS`, caps it at 254 addresses and 16 concurrent probes, and uses only SNMPv3 GET/walk requests. Found devices are added for review; no configuration is written. Automatic periodic discovery remains disabled by default.
6. Use **Model down** or **Model withdraw** actions to preview interface/route impacts. These create simulation and audit records and never change the device.

The loopback mock target is off by default. A mock SNMP agent can only use a
loopback address when `TWINGUARD_ALLOW_LOOPBACK_SNMP_MOCK=true` is explicitly
set.

## 4. Sign-in and authorization

Local account passwords are stored as scrypt verifiers. Session tokens are
signed with `TWINGUARD_AUTH_SECRET_KEY`, held in client memory, and expire after
30 minutes. The UI attempts to sign out when an API request receives HTTP 401.
The sign-in endpoint throttles after five failures per username/client pair in
ten minutes. This limiter is process-local; a multi-worker deployment needs a
shared rate-limit store before it is used for a larger environment.

The backend enforces roles independently of the Flutter navigation:

- `viewer`: read-only inventory and security views.
- `analyst`: discovery, security lab checks, and simulations.
- `network_admin`: managed Layer 3 inventory and read-only polling.
- `admin`: all current lab functions.

The Tailscale identity allowlist, when enabled, maps its approved users to the
admin role. Keep Uvicorn on loopback when trusting Tailscale Serve identity
headers.

## 5. Security lab check scope

**Security lab checks** inspects local source patterns and settings only. It
does not send SQL injection/XSS payloads to a service, attempt passwords,
scan a subnet, or probe blockchain nodes. It reports blockchain analysis as
`not configured` because this repository contains no contract target. Add a
local chain/testnet contract and a separate allowlisted analyzer before
claiming blockchain coverage.

The login throttle is a defensive control; it is not a credential-guessing
tool. Any later active assessment must explicitly name an owned test target and
remain on the isolated lab network.
