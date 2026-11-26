# TwinGuard backend scan hardening

## Changes
- Raised the automatic private IPv4 discovery ceiling from 512 to 4,094 usable hosts (up to a /20).
- Kept the selected-interface, private-IPv4, and Wi-Fi association checks.
- Replaced the all-target asyncio task fan-out with streaming batches of 256 addresses and at most 64 concurrent ping subprocesses.
- Added subprocess cleanup on timeout/cancellation.
- Corrected scan eligibility errors so oversized subnets and unassociated Wi-Fi are reported separately.
- Added OS-reported local interface link state to the connection-check response. A down Ethernet link is reported as a suspected Layer 1 issue, not proof that a cable was unplugged.
- Added tests for /20 scan size, concurrency bounds, response ordering, and interface link-state reporting.

## Verification performed
- `python -m py_compile app/services/network_discovery.py app/api/routes/discovery.py`
- `PYTHONPATH=. python -m pytest -q` — 5 passed
- `python -m compileall -q app`

## Important limitations
- ICMP filtering can hide live devices. A missing ping response is not proof of device failure or physical disconnection.
- `psutil` interface state is OS-reported local adapter state. Exact cable/link diagnostics may require platform-specific carrier data, managed-switch telemetry, or an enrolled endpoint agent.
- The 4,094-host ceiling is an intentional safety bound; larger networks are rejected rather than scanned automatically.
- These are backend source changes only. Flutter UI changes, end-to-end live network scanning, Windows adapter behavior, and APK build/install have not been verified here.
