# TwinGuard Edge — Security Model and Limitations

## 1. Intended use

TwinGuard Edge is intended for authorized monitoring and administration of networks and endpoints that the operator owns or has explicit permission to manage.

The application is designed around visibility, evidence collection and constrained diagnostics. It is not intended to provide stealth access, unrestricted remote execution or destructive network control.

## 2. Access-control layers

TwinGuard Edge has separate access-control mechanisms for different actors.

### Application/API operator access

- The backend can optionally trust Tailscale Serve identity headers when `TAILSCALE_TRUST_IDENTITY_HEADERS=true`.
- The configured `TAILSCALE_ADMIN_USERS` allowlist determines which Tailscale identities are accepted.
- The nested Layer 3 lab backend permits loopback browser access in development mode and private lab-subnet clients listed in `TWINGUARD_MANAGEMENT_CIDRS`; the phone-lab launcher sets this CIDR to the detected local subnet. These exceptions are disabled outside development mode. See [Login-Free Application Access](ACCESS_MODEL.md).
- Selected management endpoints use `require_admin_access`, which accepts a configured `X-Admin-Key` or an allowlisted Tailscale identity.

The root Flutter entry point currently opens the application shell directly. This does not mean every backend management endpoint is unauthenticated.

### Endpoint agent access

Endpoint agent access is separate from operator access:

1. Enrollment requires the configured `TWINGUARD_ENROLLMENT_KEY`.
2. The backend issues a per-agent bearer token at successful enrollment.
3. The backend stores a hash of the token.
4. Telemetry and command exchange require the agent ID and bearer token.
5. Agent credentials must remain private and must not be committed to the repository.

Removing an interactive application login must not remove this agent authentication.

## 3. Remote-management restrictions

The remote action queue accepts only explicit allowlisted operation types:

- Inventory refresh.
- Network diagnostics.
- Windows service listing.
- Listening-port listing.

The current design does not expose:
- Arbitrary shell or PowerShell execution.
- Arbitrary command strings.
- Remote file writes.
- Service restart or shutdown.
- Firewall configuration changes.
- Remote desktop control.

Any future privileged or destructive action requires a separate security design, explicit authorization, auditability and approval controls.

## 4. Discovery and monitoring limits

- Discovery is bounded to eligible private IPv4 subnets up to /20.
- ICMP filtering can hide devices.
- A failed ping is not proof that a device is powered off or disconnected.
- ARP discovery is limited to the local Layer 2 broadcast domain.
- Wi-Fi SSID and interface information depend on operating-system permissions and available APIs.
- Hyper-V adapter exclusion uses interface-name classification and is not a universal virtual-adapter detector.
- Bandwidth values are derived from local interface counters, not a public internet speed test.

## 5. Endpoint telemetry limits

- Process and socket ownership data requires an installed and enrolled endpoint agent.
- The backend stores the latest endpoint snapshot for an agent; it is not a full process-event history.
- Virtual-interface classification is heuristic and may not identify every vendor-specific adapter.
- Endpoint listening ports are not physical switch ports.

## 6. Topology limits

- Network and gateway nodes are based on stored configuration and observations.
- Exact physical switch port status requires managed-switch SNMP or vendor API integration.
- Confirmed downstream relationships require reliable switch forwarding/topology telemetry such as suitable LLDP/CDP or managed-switch data.
- A subnet router or Tailscale connection does not automatically provide an endpoint monitoring agent.

## 7. Risk assessment limits

The current device risk assessment is a transparent weighted-rules baseline. It is not:
- A trained Random Forest model.
- A calibrated probability of breach.
- Proof that a device is compromised.
- A replacement for analyst review.

A supervised model should not be claimed until a reviewed labelled dataset exists and the model has been validated on time-separated data.

## 8. Sandbox limits

Sandbox failure scenarios are application-level simulations. They:
- Do not send attack traffic.
- Do not disable network interfaces.
- Do not stop endpoint services.
- Do not modify router or switch configuration.
- Do not execute untrusted binaries.

Potentially affected devices are not confirmed dependencies unless supported by real topology or service evidence. The feature is not yet an isolated VM/container malware-analysis sandbox.

## 9. Deployment guidance

- Keep the backend bound to loopback when trusting Tailscale Serve identity headers.
- Use Tailscale Serve for private access; do not expose the backend directly to the public internet while trusting proxy identity headers.
- Do not use Tailscale Funnel for this management application.
- Protect the project `.env`, SQLite database and agent credential storage.
- Never commit real admin keys, enrollment keys, bearer tokens or private endpoint data.
- Use HTTPS for remote access.
- Review and audit any future changes to remote-management permissions.

## 10. Known unimplemented capabilities

The current application does not provide:
- SNMP physical switch-port state collection.
- Confirmed physical switch downstream mapping.
- Remote desktop.
- Arbitrary remote shell or PowerShell.
- General-purpose remote site monitoring.
- A trained machine-learning breach classifier.
- A disposable malware-execution sandbox.

These capabilities must not be represented as implemented in documentation, demonstrations or a resume.