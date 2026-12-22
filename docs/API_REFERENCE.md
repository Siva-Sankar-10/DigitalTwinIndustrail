# TwinGuard Edge — API Reference

Base URL for the local development setup:

`http://127.0.0.1:8765/api/v1`

The exact host and port depend on the Uvicorn command used to start the backend. Unless stated otherwise, request and response bodies use JSON.

## System

| Method | Endpoint | Purpose |
|---|---|---|
| GET | `/health` | Checks API and database health. |
| GET | `/api/v1/system` | Returns application version, environment and capability flags. |
| GET | `/` | Returns backend metadata or the built Flutter web application at the root URL when available. |

## Networks and devices

| Method | Endpoint | Purpose |
|---|---|---|
| POST | `/api/v1/networks` | Creates a network record. |
| GET | `/api/v1/networks` | Lists saved networks and current connection indicators. |
| GET | `/api/v1/devices` | Lists devices; supports network and other documented query filters. |
| GET | `/api/v1/devices/{device_id}` | Retrieves one device record. |
| GET | `/api/v1/devices/{device_id}/observations` | Retrieves device observation history. |
| POST | `/api/v1/devices/{device_id}/observations` | Adds a device observation. |
| POST | `/api/v1/devices/reconcile-status` | Reconciles device status using observation evidence. |

For network-scoped inventory, use the `network_id` query parameter on `GET /api/v1/devices`. The dashboard uses this filter for networks currently reported as connected.

## Discovery

| Method | Endpoint | Purpose |
|---|---|---|
| GET | `/api/v1/discovery/local-networks` | Lists eligible local network interfaces and scan metadata. |
| POST | `/api/v1/discovery/scan` | Runs a bounded discovery scan for the selected interface. |
| POST | `/api/v1/discovery/connection-check` | Reports monitoring-host connection/interface checks. |

Discovery is limited to eligible private IPv4 networks up to /20. ICMP filtering can prevent a responding device from being observed; no ping response is not proof that the device is offline.

## Topology

| Method | Endpoint | Purpose |
|---|---|---|
| GET | `/api/v1/topology/{network_id}` | Returns network-scoped topology nodes, edges and device information. |

Topology relationships must be interpreted according to their evidence. A configured gateway or inferred relationship is not automatically proof of a physical switch connection.

## Security

| Method | Endpoint | Purpose |
|---|---|---|
| GET | `/api/v1/security/findings` | Lists security findings. |
| GET | `/api/v1/security/risk-assessments` | Returns transparent rules-based device risk triage. |

Risk assessment is a rules-based baseline. It is not a trained machine-learning classifier or a breach probability.

## Endpoint agent

| Method | Endpoint | Purpose |
|---|---|---|
| POST | `/api/v1/endpoint/enroll` | Enrolls an endpoint using the configured enrollment key. |
| POST | `/api/v1/endpoint/telemetry` | Accepts authenticated endpoint telemetry. |
| GET | `/api/v1/endpoint/commands/poll` | Allows an authenticated agent to claim a queued command. |
| POST | `/api/v1/endpoint/commands/{action_id}/result` | Accepts the authenticated agent's command result. |
| GET | `/api/v1/endpoint/agents` | Lists enrolled endpoint agents. |
| GET | `/api/v1/endpoint/agents/{agent_id}/snapshot` | Retrieves the latest stored snapshot for an agent. |
| GET | `/api/v1/endpoint/virtual-ports` | Lists endpoint virtual-interface and listening-port observations. |

Agent enrollment uses the `X-Enrollment-Key` header. Agent telemetry and command exchange use `X-Agent-ID` and an `Authorization: Bearer <agent-token>` header. The agent token is issued at enrollment and must be stored securely by the agent.

## Remote management

| Method | Endpoint | Purpose |
|---|---|---|
| POST | `/api/v1/remote/actions` | Queues one allowlisted action for an active endpoint agent. |
| GET | `/api/v1/remote/actions` | Lists recent remote action history. |

Remote management is limited to the allowlisted read-only action types documented in [Project Status](PROJECT_STATUS.md) and [Security and Limitations](SECURITY_AND_LIMITATIONS.md).

## Sandbox

| Method | Endpoint | Purpose |
|---|---|---|
| POST | `/api/v1/sandbox/simulations` | Creates a model-only failure simulation. |
| GET | `/api/v1/sandbox/simulations` | Lists simulation history; may be filtered by network. |

Simulations do not change live network equipment or endpoint state.

## Monitoring

| Method | Endpoint | Purpose |
|---|---|---|
| GET | `/api/v1/monitoring/bandwidth` | Returns interface throughput sample and bounded historical data. |

Measurements are derived from operating-system interface byte counters, not an internet speed-test service.

## Access-control notes

- When `TAILSCALE_TRUST_IDENTITY_HEADERS=true`, the backend's HTTP middleware requires an allowlisted `Tailscale-User-Login` identity for application API requests, with a narrowly scoped localhost development-browser exception.
- Some endpoint inventory and remote management routes additionally use `require_admin_access`, which accepts a configured `X-Admin-Key` or an allowlisted Tailscale identity.
- Endpoint agent enrollment and agent-to-server communication use their own enrollment key and per-agent bearer token.
- Do not expose the backend directly to a LAN or the public internet while trusting proxy identity headers. Keep the backend loopback-bound behind the intended private proxy.

For exact configuration and safe deployment steps, see [Development Guide](DEVELOPMENT_GUIDE.md), [Security and Limitations](SECURITY_AND_LIMITATIONS.md), and [Tailscale Mobile Setup](../TAILSCALE_MOBILE_SETUP.md).