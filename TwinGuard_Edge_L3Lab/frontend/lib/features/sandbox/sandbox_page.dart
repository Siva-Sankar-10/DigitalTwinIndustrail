import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../../services/device_api.dart';
import '../../services/auth_session.dart';
import '../../widgets/page_frame.dart';

class SandboxPage extends StatefulWidget {
  const SandboxPage({super.key});

  @override
  State<SandboxPage> createState() => _SandboxPageState();
}

class _SandboxPageState extends State<SandboxPage> {
  final _devicesApi = DeviceApiClient();
  final http.Client _http = SessionHttpClient();
  final _portController = TextEditingController(text: '443');
  List<NetworkRecord> _networks = [];
  List<DeviceRecord> _devices = [];
  String? _networkId;
  String? _deviceId;
  String _scenario = 'router_failure';
  String? _error;
  Map<String, dynamic>? _result;
  bool _loading = true;
  bool _running = false;

  final _scenarios = {
    'router_failure': 'Router failure',
    'switch_uplink_failure': 'Switch uplink failure',
    'host_failure': 'Endpoint failure',
    'dns_failure': 'DNS service failure',
    'virtual_port_failure': 'Virtual service port failure',
  };
  final _scenarioGuides = const {
    'router_failure': (
      'Gateway outage',
      'Devices may retain local link but lose internet and inter-subnet routing. DHCP or DNS forwarding may also fail if hosted on the gateway.',
      'Check gateway reachability, WAN/LAN links, route redundancy, DHCP and DNS placement.',
    ),
    'switch_uplink_failure': (
      'Switch uplink outage',
      'Devices behind the failed uplink may lose upstream connectivity; same-switch local traffic may continue. Exact downstream devices require switch-port mapping.',
      'Inspect uplink state, trunk VLANs, spanning tree, LACP and redundant uplinks.',
    ),
    'host_failure': (
      'Server or endpoint outage',
      'Applications and services hosted only on the selected endpoint may become unavailable to their clients.',
      'Check host health, endpoint-agent last-seen, application services, backups and replicas.',
    ),
    'dns_failure': (
      'DNS resolver outage',
      'New hostname lookups may fail. Existing sessions and cached DNS entries can continue until their cache or TTL expires.',
      'Check resolver health, port 53, client DNS configuration, forwarders and authoritative zones.',
    ),
    'virtual_port_failure': (
      'Listening service port outage',
      'New connections to the selected service port may be refused or time out. The real socket and service are not changed.',
      'Verify the expected listener, host firewall, service health, logs and redundant service targets.',
    ),
  };

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _devicesApi.close();
    _http.close();
    _portController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final networks = await _devicesApi.listNetworks();
      final selected =
          networks.where((n) => n.connectedNow).firstOrNull ??
          networks.firstOrNull;
      final devices = selected == null
          ? <DeviceRecord>[]
          : await _devicesApi.listDevices(networkId: selected.id);
      if (!mounted) return;
      setState(() {
        _networks = networks;
        _networkId = selected?.id;
        _devices = devices;
        _deviceId = devices.firstOrNull?.id;
        _loading = false;
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error.toString();
          _loading = false;
        });
      }
    }
  }

  Future<void> _selectNetwork(String? id) async {
    if (id == null) return;
    final devices = await _devicesApi.listDevices(networkId: id);
    if (!mounted) return;
    setState(() {
      _networkId = id;
      _devices = devices;
      _deviceId = devices.firstOrNull?.id;
      _result = null;
    });
  }

  Future<void> _run() async {
    final offlinePreview = _networkId == null;
    if (!offlinePreview && {
          'router_failure',
          'switch_uplink_failure',
          'host_failure',
          'virtual_port_failure',
        }.contains(_scenario) &&
        _deviceId == null) {
      setState(() => _error = 'Select a target device for this scenario.');
      return;
    }
    setState(() {
      _running = true;
      _error = null;
      _result = null;
    });
    try {
      if (offlinePreview) {
        final guide = _scenarioGuides[_scenario]!;
        if (!mounted) return;
        setState(() {
          _result = {
            'simulation_only': true,
            'real_network_modified': false,
            'packets_sent': false,
            'scenario': _scenario,
            'network': {'id': 'mock-lab', 'name': 'Offline Mock Lab', 'cidr': 'synthetic only'},
            'target_device': {'hostname': _scenarios[_scenario], 'device_type': _scenario, 'ip_address': 'not assigned'},
            'potential_impact_count': 0,
            'potentially_affected_devices': [],
            'confidence': 'illustrative_only',
            'limitations': 'No network inventory is connected. This report uses a synthetic router → switch → endpoint diagram and contains no live measurements.',
            'scenario_details': {'title': guide.$1, 'what_happens': guide.$2, 'recommended_checks': [guide.$3]},
            'assumptions': ['Synthetic offline preview only.', 'No packets sent and no real device selected.'],
          };
          _running = false;
        });
        return;
      }
      final response = await _http.post(
        Uri.parse('$apiBaseUrl/sandbox/simulations'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'network_id': _networkId,
          'scenario': _scenario,
          'target_device_id': _deviceId,
          'port_number': _scenario == 'virtual_port_failure'
              ? int.tryParse(_portController.text.trim())
              : null,
        }),
      );
      final data = jsonDecode(response.body);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception(
          data is Map
              ? data['detail'] ?? response.statusCode
              : response.statusCode,
        );
      }
      if (!mounted) return;
      setState(() {
        _result = Map<String, dynamic>.from(data as Map);
        _running = false;
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error.toString();
          _running = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PageFrame(
    title: 'Sandbox & Failure Simulation',
    subtitle:
        'Model infrastructure failures using your saved network inventory without touching live systems.',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _safetyNotice(),
        SizedBox(height: 16),
        _label('Network'),
        DropdownButtonFormField<String>(
          initialValue: _networkId,
          items: _networks
              .map(
                (n) => DropdownMenuItem(
                  value: n.id,
                  child: Text('${n.name} · ${n.cidr ?? 'No CIDR'}'),
                ),
              )
              .toList(),
          onChanged: _loading ? null : _selectNetwork,
          decoration: _decoration(),
        ),
        SizedBox(height: 12),
        _label('Failure scenario'),
        DropdownButtonFormField<String>(
          initialValue: _scenario,
          items: _scenarios.entries
              .map((e) => DropdownMenuItem(value: e.key, child: Text(e.value)))
              .toList(),
          onChanged: (v) => setState(() {
            _scenario = v ?? _scenario;
            _result = null;
          }),
          decoration: _decoration(),
        ),
        const SizedBox(height: 12),
        _scenarioGuide(),
        if (_scenario != 'dns_failure') ...[
          SizedBox(height: 12),
          _label('Target device'),
          DropdownButtonFormField<String>(
            initialValue: _deviceId,
            items: _devices
                .map(
                  (d) => DropdownMenuItem(
                    value: d.id,
                    child: Text(
                      '${d.hostname ?? d.deviceType} · ${d.interfaces.firstOrNull?.ipAddress ?? 'No IP'}',
                    ),
                  ),
                )
                .toList(),
            onChanged: (v) => setState(() => _deviceId = v),
            decoration: _decoration(),
          ),
        ],
        if (_scenario == 'virtual_port_failure') ...[
          SizedBox(height: 12),
          _label('Observed listening port number'),
          TextField(
            controller: _portController,
            keyboardType: TextInputType.number,
            decoration: _decoration().copyWith(hintText: 'Example: 443'),
          ),
        ],
        SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: _running || _loading ? null : _run,
            icon: _running
                ? SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Icon(Icons.science_outlined),
            label: Text(_running ? 'Simulating…' : 'Run sandbox simulation'),
          ),
        ),
        if (_error != null) _message(_error!),
        if (_result != null) ...[_resultCard(_result!)],
      ],
    ),
  );

  Widget _safetyNotice() => Container(
    width: double.infinity,
    padding: EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
    ),
    child: Text(
      'ISOLATED MODEL ONLY: this simulation does not disable interfaces, stop services, change router settings, send attack traffic or modify the live network. Impact is estimated from stored device membership. Physical downstream paths require switch-port telemetry.',
      style: TextStyle(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
        fontSize: 12,
        height: 1.5,
      ),
    ),
  );
  Widget _label(String value) => Padding(
    padding: EdgeInsets.only(bottom: 6),
    child: Text(
      value,
      style: TextStyle(
        color: Theme.of(context).colorScheme.onSurface,
        fontWeight: FontWeight.w600,
        fontSize: 12,
      ),
    ),
  );
  InputDecoration _decoration() => InputDecoration(
    filled: true,
    fillColor: Theme.of(context).colorScheme.surfaceContainer,
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: BorderSide(
        color: Theme.of(context).colorScheme.outlineVariant,
      ),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: BorderSide(
        color: Theme.of(context).colorScheme.outlineVariant,
      ),
    ),
  );
  Widget _message(String value) => Padding(
    padding: EdgeInsets.only(top: 12),
    child: Text(
      value,
      style: TextStyle(color: Color(0xFFFFB45C), fontSize: 12),
    ),
  );
  Widget _scenarioGuide() {
    final guide = _scenarioGuides[_scenario]!;
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            guide.$1,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurface,
              fontWeight: FontWeight.w700,
              fontSize: 13,
            ),
          ),
          SizedBox(height: 6),
          Text(
            guide.$2,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 11,
              height: 1.45,
            ),
          ),
          SizedBox(height: 7),
          Text(
            'Recommended checks: ${guide.$3}',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 10,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }

  Widget _scenarioDetailsCard(Map<String, dynamic> details) {
    if (details.isEmpty) return const SizedBox.shrink();
    final symptoms = details['expected_symptoms'] as List<dynamic>? ?? [];
    final checks = details['recommended_checks'] as List<dynamic>? ?? [];
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            details['title']?.toString() ?? 'Failure scenario',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurface,
              fontWeight: FontWeight.w700,
              fontSize: 13,
            ),
          ),
          SizedBox(height: 7),
          Text(
            details['what_happens']?.toString() ?? '',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurface,
              fontSize: 11,
              height: 1.45,
            ),
          ),
          if (symptoms.isNotEmpty) ...[
            SizedBox(height: 9),
            Text(
              'Expected symptoms',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurface,
                fontWeight: FontWeight.w700,
                fontSize: 11,
              ),
            ),
            ...symptoms.map(
              (v) => Text(
                '• $v',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  fontSize: 10,
                ),
              ),
            ),
          ],
          if (details['operational_impact'] != null) ...[
            SizedBox(height: 8),
            Text(
              'Operational impact: ${details['operational_impact']}',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontSize: 10,
                height: 1.4,
              ),
            ),
          ],
          if (checks.isNotEmpty) ...[
            SizedBox(height: 8),
            Text(
              'Recommended checks',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurface,
                fontWeight: FontWeight.w700,
                fontSize: 11,
              ),
            ),
            ...checks.map(
              (v) => Text(
                '• $v',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  fontSize: 10,
                ),
              ),
            ),
          ],
          if (details['recovery_guidance'] != null) ...[
            SizedBox(height: 8),
            Text(
              'Recovery guidance: ${details['recovery_guidance']}',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontSize: 10,
                height: 1.4,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _resultCard(Map<String, dynamic> data) {
    final affected =
        data['potentially_affected_devices'] as List<dynamic>? ?? [];
    return Container(
      margin: EdgeInsets.only(top: 18),
      padding: EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.check_circle_outline,
                color: Theme.of(context).colorScheme.primary,
              ),
              SizedBox(width: 8),
              Text(
                'Simulation completed',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurface,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          SizedBox(height: 8),
          Text(
            'Potentially affected devices: ${data['potential_impact_count']}',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurface,
              fontSize: 13,
            ),
          ),
          Text(
            'Confidence: ${data['confidence']}',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 11,
            ),
          ),
          const SizedBox(height: 10),
          _mockTopologyDiagram(),
          SizedBox(height: 8),
          _scenarioDetailsCard(
            data['scenario_details'] as Map<String, dynamic>? ?? {},
          ),
          SizedBox(height: 8),
          Text(
            data['limitations']?.toString() ?? '',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 11,
              height: 1.4,
            ),
          ),
          if (data['assumptions'] is List) ...[
            SizedBox(height: 8),
            Text(
              'Simulation assumptions',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurface,
                fontWeight: FontWeight.w700,
                fontSize: 12,
              ),
            ),
            ...(data['assumptions'] as List).map(
              (value) => Padding(
                padding: EdgeInsets.only(top: 4),
                child: Text(
                  '• $value',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    fontSize: 10,
                    height: 1.4,
                  ),
                ),
              ),
            ),
          ],
          Divider(color: Theme.of(context).colorScheme.outlineVariant),
          ...affected.map((raw) {
            final item = Map<String, dynamic>.from(raw as Map);
            return Padding(
              padding: EdgeInsets.only(bottom: 7),
              child: Text(
                '${item['hostname'] ?? item['device_type']} · ${item['ip_address'] ?? 'No IP'} · ${item['impact_classification']}',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurface,
                  fontSize: 11,
                ),
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _mockTopologyDiagram() => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(color: Theme.of(context).colorScheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(10)),
    child: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Topology used by this report', style: TextStyle(fontWeight: FontWeight.w700)),
      SizedBox(height: 10),
      Center(child: Text('Internet / WAN  →  Router  →  Layer 3 Switch  →  Server / Endpoint', textAlign: TextAlign.center)),
      SizedBox(height: 6),
      Center(child: Text('Synthetic relationship · no live topology data', style: TextStyle(fontSize: 11))),
    ]),
  );
}

extension _FirstOrNull<T> on Iterable<T> {
  T? get firstOrNull {
    final it = iterator;
    return it.moveNext() ? it.current : null;
  }
}
