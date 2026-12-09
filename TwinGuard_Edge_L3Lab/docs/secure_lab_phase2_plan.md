# TwinGuard Edge — Secure Lab Phase 2 Plan

## Goal

Extend the current local-first network inventory into a defensible Layer 3 lab
monitoring and response console while keeping the existing checkout untouched.
All device discovery and security checks must be explicitly scoped to assets
owned by or authorized for this lab.

## Current baseline

- FastAPI, SQLAlchemy, SQLite, and a Flutter client.
- Local IPv4 ICMP/ARP discovery, endpoint telemetry, explainable endpoint
  detections, read-only endpoint diagnostics, and model-only failure scenarios.
- Topology edges can represent inferred membership or observed LLDP neighbors. The read-only SNMPv3 inventory API supports bounded subnet discovery inside a private CIDR allowlist and external environment references for authPriv secrets. It does not provide a router configuration write adapter.
- Security findings are derived from latest endpoint snapshots. They are not a
  full network IDS and are not proof of compromise.
- The dashboard refreshes every 15 seconds; this is polling, not push delivery.

## Proposed delivery stages

### Stage A — Identity, authorization, and audit foundation

- Add explicit user sign-in and server-side authorization. Hiding a button in
  Flutter is not an authorization check.
- Separate viewer, analyst, and network-operator permissions. Keep device
  configuration write access disabled until a deployment explicitly enables
  an approved adapter and policy.
- Store password verifiers with a modern password hash, rate-limit login, and
  audit sign-in, alert acknowledgement, scan, and management requests.
- Keep API and device credentials out of source control and plaintext database
  fields. Require secrets to be provisioned locally.

Initial implementation in this lab copy includes local accounts, scrypt
password verifiers, short-lived HMAC-signed bearer sessions, login throttling,
security audit events, and backend role checks. It also permits the configured
Tailscale allowlist as an administrator identity. The first account is created
locally with `python -m app.create_user USERNAME admin`.

### Stage B — Layer 3 inventory and evidence-backed topology

- Start with SNMPv3 `authPriv` and read-only credentials for inventory and
  telemetry. Use standards-based IF-MIB/IP-MIB/LLDP-MIB where devices support
  them; adapt vendor-specific fields behind a driver interface.
- Record interface state, VLAN/routing neighbor evidence, device identity,
  source, timestamp, and confidence. Keep observed relationships distinct
  from inferred relationships.
- Do not enable SNMP writes, CLI writes, or configuration changes in this
  stage.

Initial implementation in this lab copy provides SNMPv3 authPriv read-only
polling for system identity, interface state, and IPv4 route-table inventory.
Targets must be private literal addresses inside `TWINGUARD_MANAGEMENT_CIDRS`;
loopback is disabled unless explicitly enabled for a mock agent. Secret values
remain in the backend environment and only environment-variable references are
stored in a device profile. A deterministic local mock switch fixture supports
the inventory and simulation UI without making any network request. An operator-initiated subnet discovery is limited to 254 addresses and 16 concurrent SNMPv3 probes. Automatic periodic discovery remains disabled unless an administrator explicitly configures it.

### Stage C — Threat alerts

- Normalize findings into persisted alert events with severity, evidence,
  first/last observed times, affected asset, and acknowledgement state.
- Show a non-blocking in-app alert for new high/critical events, with dedupe so
  periodic polling does not repeatedly pop up the same event.
- Keep alert text rendered as plain UI text; never treat device or process
  strings as HTML.
- Distinguish a rule match from confirmed compromise and display telemetry
  coverage beside any clear state.

Initial implementation in this lab copy adds a severity popup for newly
observed finding IDs while the dashboard is open. It deduplicates repeated
polls in that session and links to Security Intelligence. Durable alert history
and acknowledgement are still future work.

### Stage D — Scoped security checks

- Run checks only against an explicit lab allowlist and only after an operator
  selects the target and test profile.
- SQL injection and XSS checks should use the included lab application or a
  specifically authorized test URL, with non-destructive probes and bounded
  request rates.
- Brute-force validation should verify the application's rate limiting and
  account lockout using a controlled test account; do not guess credentials on
  network devices.
- Blockchain checks apply only to local development chains or testnets and
  contracts the operator owns. The current project has no blockchain module.
- Record test scope, checks run, result, and timestamp. Do not label a test as
  complete when no target was configured.

### Stage E — Controlled device changes (optional, later)

- Add a vendor adapter only after the lab device models and supported protocol
  are known.
- Default to change preview/dry-run. Require a privileged role, explicit
  per-change confirmation, audit record, timeout, and a recovery/rollback plan
  before any real configuration write.
- Keep management traffic on the isolated lab management network and use
  device-specific least-privilege credentials.

## Remaining inputs before real device and application assessments

The initial integration is vendor-neutral SNMPv3 authPriv, read-only polling,
and simulation-only changes, as selected for this lab copy. Before connecting
hardware, configure the exact private management CIDR and provision its
read-only credentials locally. The exact device models are still useful for
validating supported OIDs. SQLi/XSS assessment beyond local source review and
blockchain checks need an owned local app or contract target; none is configured
yet.

Never paste passwords, SNMP auth/priv keys, API tokens, or private keys into
chat or commit them. Provision secrets on the lab host using a local secret
store or environment configuration.

## Validation gate

Before a lab network integration is called complete, verify account and role
checks, secret redaction, audit records, allowlist enforcement, read-only
device queries, alert deduplication, and failure behavior when a device is
unreachable. Tests must use a mock device or the explicitly authorized lab
targets only.
