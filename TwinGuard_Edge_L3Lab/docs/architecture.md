# TwinGuard Edge - Deployment Architecture

## Deployment model

Hybrid local and remote network monitoring.

## Primary monitoring host

- Windows 11
- Python 3.12
- FastAPI
- SQLite
- Flutter client

## Remote connectivity

- Tailscale private connectivity
- Authorized subnet routing
- Remote monitoring probes where necessary
- Identity-based access control
- Encrypted communication

## Monitoring sources

- ARP
- ICMP
- SNMP
- LLDP
- CDP
- Router inventory
- Endpoint telemetry
- Network interface telemetry

## Important limitations

- ARP is local-link discovery.
- LLDP and CDP require suitable local infrastructure access.
- SNMP and ICMP require network reachability and authorization.
- A subnet router does not automatically provide a monitoring agent.
- Tailscale connectivity does not automatically authorize management actions.

## Security principles

- No public exposure of management ports.
- Read-only monitoring by default.
- Explicit authorization for remote changes.
- Audit all management actions.
- Never store plaintext credentials.
- Distinguish real telemetry from simulated telemetry.

## Initial storage

SQLite for the primary local deployment.
PostgreSQL may be considered for future multi-user deployment.

## Application clients

- Flutter Windows
- Flutter Android

## Operating model

The local monitoring host stores observations and continues local monitoring
when internet connectivity is unavailable, subject to local network access.

Remote connectivity and cross-site synchronization require working network
connectivity and the relevant Tailscale services.
