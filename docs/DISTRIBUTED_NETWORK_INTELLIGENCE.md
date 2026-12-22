# Distributed Network Intelligence Architecture

## Goal

Extend TwinGuard Edge into a distributed, local-first monitoring and network digital-twin platform for networks and endpoints the operator owns or is explicitly authorized to monitor.

This document is the architecture baseline. It does not claim that the features below are already implemented. Each capability must be implemented, tested and then moved from Planned to Implemented in the project status.

## 1. Deployment model

### Edge monitoring nodes

Run a monitoring node on each authorized site or network segment. An edge node:

- Enumerates operating-system network interfaces and routes.
- Discovers devices only on explicitly approved CIDRs.
- Collects ARP/neighbor, ICMP, DNS, DHCP lease, SNMP and LLDP/CDP evidence where available and authorized.
- Runs an optional endpoint agent for host telemetry.
- Performs local event correlation and queues events durably while offline.
- Initiates outbound connections to the central service over the Tailscale network.

A monitoring node must not assume that one machine can see every VLAN, Wi-Fi client-isolation domain or routed subnet. Deploy a probe in each required visibility zone or configure an authorized subnet router and appropriate sensor.

### Central control plane

The central service:

- Receives authenticated edge events.
- Normalizes network, device, flow and alert records.
- Applies trust policy and threat-correlation rules.
- Stores the canonical inventory and audit history.
- Serves the Flutter operator client.
- Publishes alerts to authorized mobile clients.

The central service must not accept agent identity from arbitrary HTTP headers. Trust identity headers only when they are injected by a verified Tailscale Serve/reverse-proxy boundary, and restrict access with tailnet ACLs/grants plus an application-level operator allowlist.

## 2. Data flow

1. Edge node enumerates interfaces and approved network ranges.
2. Discovery and telemetry collectors create timestamped observations with source and confidence.
3. The local durable queue stores observations before delivery.
4. The edge node sends batches to the central API through its Tailscale IP or a Tailscale Serve endpoint.
5. The central API authenticates the node, validates the schema, deduplicates events and persists them.
6. Correlation services update device state, detect new/untrusted devices and create findings.
7. Authorized Flutter clients retrieve events over the same private API.
8. Mobile push notifications may be sent through the platform push service (FCM/APNs). Tailscale transports private API traffic; it does not itself guarantee background mobile push delivery.

## 3. Storage responsibilities

Do not add several databases merely to have more technologies. Every datastore needs a defined workload, operational owner, backup policy and failure behaviour.

| Component | Recommended role | Required? |
|---|---|---|
| SQLite | Local edge cache, offline event spool and single-node development | Yes for current local-first mode |
| PostgreSQL | Canonical central relational store for users, sites, networks, devices, trust decisions, alerts, audit events and topology metadata | Recommended for central multi-node deployment |
| TimescaleDB extension | High-volume time-series retention and aggregation for interface/flow metrics | Optional; evaluate after PostgreSQL workload measurements |
| Redis | Short-lived cache, rate limits and distributed job/event coordination | Optional; never the only copy of security events |
| Supabase | Managed PostgreSQL hosting and optional managed Auth/Realtime services | Optional deployment provider, not a separate database tier |
| Firebase | FCM push delivery or selected mobile services only | Optional; not the canonical network inventory database |
| S3-compatible object storage | Encrypted, access-controlled storage for explicitly enabled diagnostic artifacts | Optional; avoid storing packet payloads by default |

Use SQLAlchemy repository interfaces and explicit migrations so SQLite remains supported for local/single-node use while PostgreSQL is used centrally. Do not dual-write the same authoritative record to multiple databases without an outbox, idempotency and reconciliation design.

## 4. Network discovery and identity

Record observations, not assumptions. Each observation should include:

- Site and monitoring-node identifiers.
- Interface ID, interface name, interface type and local address.
- CIDR, gateway, route and VLAN identifier when known.
- Observed IP address, MAC address, hostname and vendor when available.
- Discovery source (ARP, ICMP, DHCP, DNS, SNMP, LLDP/CDP, endpoint agent).
- First observed and last observed timestamps.
- Confidence and freshness.

An IP address is not a stable device identity. Prefer a composite identity using MAC/interface identifiers and enrolled agent identity, while preserving identity-collision evidence. MAC randomization, DHCP reassignment, NAT and virtual interfaces must be handled explicitly.

Automatic scanning must remain bounded to approved CIDRs. Do not scan arbitrary public ranges or networks merely because a route exists.

## 5. Trust and threat model

Device trust is an operator decision with an audit trail:

- trusted: explicitly approved by an authorized operator.
- untrusted: explicitly denied or not permitted by policy.
- under_review: observed but not yet approved.
- unknown: no decision has been made.

Keep trust status separate from threat severity. A trusted device can be compromised; an unknown device is not automatically malicious. Every change records actor, timestamp, reason and previous/new value.

Findings should include rule/model version, evidence references, severity, confidence, timestamps and recommended validation steps. New-device alerts should be distinct from confirmed threat alerts.

## 6. Traffic and endpoint threat detection

Layer the sensors:

- Network metadata: flow tuples, byte/packet counts, direction, duration, DNS metadata and connection outcomes.
- Network IDS: optional Suricata or Zeek sensor on an authorized observation point.
- Endpoint telemetry: enrolled agent reports process, socket, executable and host security evidence.
- Infrastructure telemetry: SNMP, DHCP, DNS, firewall and managed-switch events where configured.

ARP/ICMP discovery alone cannot identify arbitrary suspicious file content or inspect encrypted application payloads. TLS traffic normally hides payload content from passive sensors. Do not claim payload inspection unless a suitable, explicitly authorized sensor or endpoint integration provides the evidence.

Default to metadata and alert evidence. Packet capture and payload retention must be opt-in, narrowly scoped, access-controlled, encrypted and subject to a retention policy.

## 7. Tailscale transport and mobile access

- Enroll each edge node with a unique revocable identity/credential.
- Use Tailscale ACLs/grants to limit which nodes can reach the central API.
- Use HTTPS/TLS even inside the tailnet.
- Validate agent credentials at the application layer; tailnet membership alone is not enough.
- Support retry with exponential backoff, event IDs, idempotent ingestion and a local durable outbox.
- Deliver alerts only to explicitly authorized operator identities/devices.
- Record delivery attempts and acknowledgements without exposing secrets in logs.

Do not publish the management API to the public internet. Do not trust spoofable Tailscale headers unless a trusted proxy strips incoming copies and injects authenticated identity metadata.

## 8. Network digital twin and security simulation

Build a versioned topology snapshot from observed evidence. Every node and edge must carry provenance and confidence:

- Confirmed: directly observed from reliable infrastructure telemetry.
- Inferred: derived from routing, ARP or endpoint observations.
- Configured: manually entered by an operator.
- Simulated: generated only inside a scenario.

Run scenarios against an isolated in-memory or disposable simulation model. Examples include gateway loss, DNS failure, ACL misconfiguration, suspicious lateral movement path, exposed service and segmentation-policy validation. Simulation must not send attack traffic or modify production devices.

Security-check output must state assumptions, simulated impact, affected nodes, confidence, remediation and whether the result was validated against live evidence. Do not label the system “non-vulnerable”; security is risk reduction, not a permanent binary state.

## 9. Security controls

- Least-privilege service accounts and role-scoped operator access.
- Unique edge-node credentials, rotation and revocation.
- Strict input validation, request size limits and rate limiting.
- Network allowlists for discovery and remote diagnostics.
- Read-only collection by default; separate approval for any future changes.
- Append-only audit trail for trust decisions, policy changes and operator actions.
- Secret management through environment/secret store; never commit keys.
- Dependency and container scanning, SAST, DAST in a controlled test environment.
- Automated authorization tests for cross-site and cross-agent data access.
- Encrypted backups and tested restore procedures.
- Data minimization, retention limits and access logs for packet/diagnostic artifacts.

## 10. Delivery phases and acceptance gates

### Phase A — Inventory and event foundation
- Interface and route inventory per monitoring node.
- Approved-CIDR discovery with source-tagged observations.
- Device trust workflow and audit trail.
- Durable edge outbox and authenticated central ingestion.
- Acceptance: offline queue/retry, duplicate ingestion and multi-subnet tests pass.

### Phase B — Remote visibility and alerts
- Tailscale node identity and ACL deployment guide.
- Site/network/device/alert API scopes.
- Flutter remote operator views and mobile notification integration.
- Acceptance: only allowlisted operators can view the correct site; revoked nodes cannot ingest.

### Phase C — Detection
- Flow metadata and optional IDS sensor integration.
- Endpoint process/socket correlation.
- New-device and suspicious-behaviour rules with evidence and confidence.
- Acceptance: benign baselines, false-positive review and replayable test fixtures exist.

### Phase D — Digital twin
- Provenance-aware topology snapshots.
- Isolated scenario engine and security policy checks.
- Scenario comparison and remediation reports.
- Acceptance: tests prove simulations cannot call live network mutation functions.

### Phase E — Central scale and resilience
- PostgreSQL migrations and deployment profile.
- Optional Redis/TimescaleDB/object-storage integrations only when justified.
- Backup, restore, load and failure-injection tests.
- Acceptance: measured capacity and recovery objectives are documented.

## 11. Documentation rule

For every feature or service added:

1. Update the relevant component README in the same change.
2. Update the root README capability and architecture tables.
3. Update docs/PROJECT_STATUS.md with Planned, Implemented or Validated status.
4. Update docs/API_REFERENCE.md for API changes.
5. Add configuration examples to the development/deployment guide.
6. Add tests and document the exact command/output used for validation.

Never mark a capability as implemented or validated based only on a design document.
