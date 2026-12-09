# TwinGuard Edge — Enterprise Monitoring & Security Update

## Included changes

### Network monitoring
- Adds `GET /api/v1/monitoring/bandwidth`.
- Samples operating-system byte counters from the active private IPv4 interface every two seconds in the Flutter UI.
- Persists a measurement approximately every five seconds in the new `network_bandwidth_samples` table.
- Retains the newest 10,000 samples per interface; the UI plots the latest 150 samples and shows current, peak and average download/upload throughput.
- These are interface-throughput measurements, not an ISP speed-test result. They can include LAN traffic as well as internet traffic.

### Interface filtering
- Excludes Hyper-V/vEthernet virtual adapter entries from local discovery, endpoint snapshots, monitoring and virtual-port inventory.
- Does not disable or remove any Windows adapter.
- Keeps physical Wi-Fi and Ethernet interfaces eligible because they provide the actual network connection.

### Security risk assessment
- Adds `GET /api/v1/security/risk-assessments` and a device risk assessment panel.
- Uses a transparent weighted-rules baseline based on device trust/identity state, wildcard-bound listening sockets and existing evidence-backed findings.
- It is explicitly **not** a trained Random Forest, not a breach probability and not proof of compromise.
- The current database keeps only the latest endpoint snapshot and has no reviewed leak/no-leak labels. A supervised model should only be trained after building a labelled outcome dataset and validating it on time-separated data. Synthetic labels are not used.

### Endpoint security
- Replaces the generic host-resource/process-list presentation with managed endpoint identity, operating system, status and assigned IP addresses.
- Does not list every process or PID. Evidence-backed detections remain in Security Intelligence.

### Virtual interfaces and ports
- Explains why the section may be empty and how to populate it: enroll and run the endpoint agent.
- Clarifies that endpoint socket telemetry is not physical switch-port telemetry; physical switch-port status needs a managed-switch SNMP/API integration.
- Removes PID display from the port list.

### Sandbox failure simulation
- Adds scenario-specific expected behavior, symptoms, operational impact, recommended checks and recovery guidance for router, switch uplink, endpoint, DNS and listening-port failures.
- Simulations remain non-disruptive: no interface is disabled, no service is stopped and no attack traffic is sent.
- Affected devices are described as potential impacts unless dependency/topology evidence confirms the relationship.

### Remote management
- Remote action history cards can be opened to inspect IDs, endpoint, status, timestamps, parameters, errors and returned result data.
- The API history response now includes the action payload and endpoint hostname.
- Adds an in-app explanation of the administrator API key.

## Database

`Base.metadata.create_all()` creates the new bandwidth sample table on startup. Existing tables and `.env` settings are not replaced. Keep your existing database and `.env` file.

## Apply

1. Back up the current `TwinGuard_Edge` folder.
2. Extract this ZIP into `C:\Users\shiva\Documents\TwinGuard_Edge`, preserving folder paths and allowing source files to be overwritten.
3. Do not overwrite `.env`, the `data` folder, or any credentials.
4. In `frontend` run:
   ```powershell
   flutter pub get
   flutter analyze
   flutter test
   flutter build web --release
   ```
5. Restart the backend using the existing Uvicorn command and reload the Tailscale URL.

## Verification performed in the preparation environment

- Python source compilation: passed.
- Python tests for interface filtering and sandbox guidance: 2 passed.
- FastAPI smoke checks for bandwidth and risk-assessment endpoints: HTTP 200.
- Flutter analyzer, widget tests and web build were not run in the preparation environment. Run them on the Windows development machine before deployment.
