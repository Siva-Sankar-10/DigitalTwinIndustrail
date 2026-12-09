import 'package:flutter/material.dart';

import '../../services/l3_api.dart';
import '../../widgets/page_frame.dart';

class L3DevicePage extends StatefulWidget {
  const L3DevicePage({super.key});

  @override
  State<L3DevicePage> createState() => _L3DevicePageState();
}

class _L3DevicePageState extends State<L3DevicePage> {
  final _adminKey = TextEditingController();
  final _name = TextEditingController();
  final _address = TextEditingController();
  final _cidr = TextEditingController();
  final _securityName = TextEditingController();
  final _authSecretEnv = TextEditingController();
  final _privacySecretEnv = TextEditingController();
  L3ApiClient? _api;
  List<Map<String, dynamic>> _devices = [];
  bool _busy = false;
  String? _message;
  bool _error = false;

  @override
  void dispose() {
    _api?.close();
    _adminKey.dispose();
    _name.dispose();
    _address.dispose();
    _cidr.dispose();
    _securityName.dispose();
    _authSecretEnv.dispose();
    _privacySecretEnv.dispose();
    super.dispose();
  }

  L3ApiClient get _client {
    final key = _adminKey.text.trim();
    if (_api == null || key != (_lastKey ?? '')) {
      _api?.close();
      _api = L3ApiClient(adminKey: key.isEmpty ? null : key);
      _lastKey = key;
    }
    return _api!;
  }

  String? _lastKey;

  Future<void> _load() async {
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final devices = await _client.listDevices();
      if (!mounted) return;
      setState(() {
        _devices = devices;
        _busy = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _message = error.toString();
        _error = true;
        _busy = false;
      });
    }
  }

  Future<void> _addDevice() async {
    setState(() {
      _busy = true;
      _message = null;
      _error = false;
    });
    try {
      await _client.addDevice({
        'name': _name.text.trim(),
        'address': _address.text.trim(),
        'port': 161,
        'security_name': _securityName.text.trim(),
        'auth_protocol': 'SHA256',
        'auth_secret_env': _authSecretEnv.text.trim(),
        'privacy_secret_env': _privacySecretEnv.text.trim(),
      });
      _name.clear();
      _address.clear();
      _securityName.clear();
      _authSecretEnv.clear();
      _privacySecretEnv.clear();
      await _load();
      if (!mounted) return;
      setState(() => _message = 'Read-only SNMPv3 device profile added.');
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _message = error.toString();
        _error = true;
        _busy = false;
      });
    }
  }

  Future<void> _addMockDevice() async {
    setState(() {
      _busy = true;
      _message = null;
      _error = false;
    });
    try {
      await _client.addMockDevice();
      await _load();
      if (!mounted) return;
      setState(() => _message = 'Local mock switch added; no network request was sent.');
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _message = error.toString();
        _error = true;
        _busy = false;
      });
    }
  }

  Future<void> _discoverSubnet() async {
    setState(() {
      _busy = true;
      _message = null;
      _error = false;
    });
    try {
      final result = await _client.discoverDevices({
        'cidr': _cidr.text.trim(),
        'security_name': _securityName.text.trim(),
        'port': 161,
        'auth_protocol': 'SHA256',
        'auth_secret_env': _authSecretEnv.text.trim(),
        'privacy_secret_env': _privacySecretEnv.text.trim(),
      });
      await _load();
      if (!mounted) return;
      setState(() {
        _message = 'SNMPv3 found ${result['devices_found']} device(s); '
            'added ${((result['devices_added'] as List<dynamic>?) ?? []).length}. '
            'Read-only GET requests only.';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _message = error.toString();
        _error = true;
        _busy = false;
      });
    }
  }

  Future<void> _poll(Map<String, dynamic> device) async {
    setState(() {
      _busy = true;
      _message = null;
      _error = false;
    });
    try {
      await _client.pollDevice(device['id'].toString());
      await _load();
      if (!mounted) return;
      setState(() => _message = 'Read-only SNMPv3 poll completed.');
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _message = error.toString();
        _error = true;
        _busy = false;
      });
    }
  }

  Future<void> _simulate(
    Map<String, dynamic> device,
    Map<String, dynamic> payload,
  ) async {
    setState(() {
      _busy = true;
      _message = null;
      _error = false;
    });
    try {
      final result = await _client.simulateDevice(device['id'].toString(), payload);
      if (!mounted) return;
      setState(() => _busy = false);
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          icon: const Icon(Icons.science_rounded),
          title: const Text('L3 change simulation'),
          content: SingleChildScrollView(
            child: Text(
              '${result['scenario']}\n\n${result['note']}\n\n'
              'Simulation only: ${result['simulation_only']}\n'
              'Device modified: ${result['real_device_modified']}\n'
              'SNMP SET sent: ${result['snmp_set_sent']}',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _message = error.toString();
        _error = true;
        _busy = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return PageFrame(
      title: 'Layer 3 Lab Devices',
      subtitle: 'SNMPv3 authPriv inventory with read-only polling.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _securityNotice(),
          const SizedBox(height: 14),
          OutlinedButton.icon(
            onPressed: _busy ? null : _addMockDevice,
            icon: const Icon(Icons.science_outlined),
            label: const Text('Add local mock switch'),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _adminKey,
            obscureText: true,
            decoration: const InputDecoration(
              labelText: 'Administrator API key (optional behind Tailscale)',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              const Expanded(
                child: Text(
                  'SNMPv3 device profiles',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                ),
              ),
              IconButton(
                tooltip: 'Refresh device list',
                onPressed: _busy ? null : _load,
                icon: const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
          if (_message != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                _message!,
                style: TextStyle(
                  color: _error ? Theme.of(context).colorScheme.error : null,
                ),
              ),
            ),
          if (_busy) const LinearProgressIndicator(),
          if (_devices.isEmpty && !_busy)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text('No managed Layer 3 device profiles have been added.'),
            ),
          ..._devices.map(_deviceCard),
          const SizedBox(height: 20),
          Text(
            'Add a lab device',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 10),
          _field(_name, 'Device label'),
          _field(_address, 'Private IP address'),
          _field(_securityName, 'SNMPv3 security name'),
          _field(_authSecretEnv, 'Authentication secret environment variable'),
          _field(_privacySecretEnv, 'Privacy secret environment variable'),
          _field(_cidr, 'Allowlisted subnet to discover (for example 10.20.30.0/24)'),
          const Padding(
            padding: EdgeInsets.only(bottom: 10),
            child: Text(
              'Subnet discovery runs only when you start it. It is restricted to TWINGUARD_MANAGEMENT_CIDRS, capped at 254 hosts and 16 concurrent SNMPv3 GET probes. The app never sends SNMP SET requests.',
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              FilledButton.icon(
                onPressed: _busy ? null : _addDevice,
                icon: const Icon(Icons.add_rounded),
                label: const Text('Add one device'),
              ),
              OutlinedButton.icon(
                onPressed: _busy ? null : _discoverSubnet,
                icon: const Icon(Icons.radar_rounded),
                label: const Text('Discover allowlisted subnet'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _securityNotice() => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainer,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
    ),
    child: const Text(
      'This page only sends bounded SNMPv3 read requests for system identity, interfaces, and IPv4 routes. Configuration writes are not implemented. The target must be inside TWINGUARD_MANAGEMENT_CIDRS. Store auth and privacy secret values in the backend host environment; enter only their variable names here.',
    ),
  );

  Widget _field(TextEditingController controller, String label) => Padding(
    padding: const EdgeInsets.only(bottom: 9),
    child: TextField(
      controller: controller,
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
      ),
    ),
  );

  Widget _deviceCard(Map<String, dynamic> device) {
    final snapshot = device['snapshot'] as Map<String, dynamic>? ?? {};
    final system = snapshot['system'] as Map<String, dynamic>? ?? {};
    final interfaces = snapshot['interfaces'] as List<dynamic>? ?? [];
    final routes = snapshot['ipv4_routes'] as List<dynamic>? ?? [];
    final neighbors = snapshot['lldp_neighbors'] as List<dynamic>? ?? [];
    return Card(
      child: ExpansionTile(
        leading: Icon(
          Icons.router_rounded,
          color: device['last_status'] == 'available'
              ? const Color(0xFF27856A)
              : null,
        ),
        title: Text(device['name']?.toString() ?? 'Managed device'),
        subtitle: Text(
          '${device['address']} · ${device['last_status']} · '
          '${device['credential_configured'] == true ? 'credentials configured' : 'credentials missing'}',
        ),
        trailing: device['is_mock'] == true
            ? const Chip(label: Text('MOCK'))
            : IconButton(
                tooltip: 'Poll read-only SNMPv3 data',
                onPressed: _busy ? null : () => _poll(device),
                icon: const Icon(Icons.sync_rounded),
              ),
        children: [
          ListTile(
            title: Text(system['sys_name']?.toString() ?? 'System name unavailable'),
            subtitle: Text(system['sys_description']?.toString() ?? 'No SNMP snapshot yet'),
          ),
          ListTile(
            title: Text('Interfaces: ${interfaces.length}'),
            subtitle: Text(
              interfaces
                  .take(16)
                  .map((item) {
                    final row = item as Map<String, dynamic>;
                    return '#${row['index']} ${row['description'] ?? 'Interface'} · ${row['operational_status'] ?? 'unknown'}';
                  })
                  .join('\n'),
            ),
          ),
          if (interfaces.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Wrap(
                spacing: 8,
                runSpacing: 6,
                children: interfaces.take(16).map((item) {
                  final row = item as Map<String, dynamic>;
                  return OutlinedButton.icon(
                    onPressed: _busy
                        ? null
                        : () => _simulate(device, {
                            'scenario': 'interface_failure',
                            'interface_index': row['index'].toString(),
                          }),
                    icon: const Icon(Icons.portable_wifi_off_rounded, size: 16),
                    label: Text('Model ${row['description'] ?? row['index']} down'),
                  );
                }).toList(),
              ),
            ),
          ListTile(
            title: Text('IPv4 routes: ${routes.length}'),
            subtitle: Text(
              routes
                  .take(16)
                  .map((item) {
                    final row = item as Map<String, dynamic>;
                    return '${row['destination'] ?? '?'} via ${row['next_hop'] ?? 'direct'}';
                  })
                  .join('\n'),
            ),
          ),
          if (routes.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Wrap(
                spacing: 8,
                runSpacing: 6,
                children: routes.take(16).map((item) {
                  final row = item as Map<String, dynamic>;
                  final destination = row['destination']?.toString() ?? '';
                  return OutlinedButton.icon(
                    onPressed: _busy || destination.isEmpty
                        ? null
                        : () => _simulate(device, {
                            'scenario': 'route_withdrawal',
                            'route_destination': destination,
                          }),
                    icon: const Icon(Icons.alt_route_rounded, size: 16),
                    label: Text('Model withdraw $destination'),
                  );
                }).toList(),
              ),
            ),
          ListTile(
            title: Text('Observed LLDP neighbors: ${neighbors.length}'),
            subtitle: Text(
              neighbors.isEmpty
                  ? 'No LLDP neighbors were returned by this device.'
                  : neighbors.take(16).map((item) {
                      final row = item as Map<String, dynamic>;
                      final remoteName = row['system_name']?.toString().trim();
                      final remote = remoteName == null || remoteName.isEmpty
                          ? row['chassis_id']?.toString() ?? 'Unknown neighbor'
                          : remoteName;
                      return '${row['local_port_description'] ?? 'Port ${row['local_port_index']}'} → $remote · ${row['port_description'] ?? row['port_id'] ?? 'remote port'}';
                    }).join('\n'),
            ),
          ),
          if (device['last_error'] != null)
            ListTile(
              leading: const Icon(Icons.error_outline_rounded),
              title: Text(device['last_error'].toString()),
            ),
        ],
      ),
    );
  }
}
