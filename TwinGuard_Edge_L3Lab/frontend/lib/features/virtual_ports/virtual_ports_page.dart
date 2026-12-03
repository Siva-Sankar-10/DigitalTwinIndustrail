import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../../services/device_api.dart';
import '../../services/auth_session.dart';
import '../../widgets/page_frame.dart';

class VirtualPortsPage extends StatefulWidget {
  const VirtualPortsPage({super.key});

  @override
  State<VirtualPortsPage> createState() => _VirtualPortsPageState();
}

class _VirtualPortsPageState extends State<VirtualPortsPage> {
  final http.Client _client = SessionHttpClient();
  Timer? _timer;
  List<dynamic> _agents = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(Duration(seconds: 30), (_) => _load(silent: true));
  }

  @override
  void dispose() {
    _timer?.cancel();
    _client.close();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    if (!mounted) return;
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final response = await _client.get(
        Uri.parse('$apiBaseUrl/endpoint/virtual-ports'),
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
        _agents = (data['agents'] as List<dynamic>? ?? []);
        _loading = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return PageFrame(
      title: 'Virtual Interfaces & Ports',
      subtitle:
          'Endpoint virtual adapters and listening services, with clear coverage status.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _notice(),
          SizedBox(height: 10),
          _howToPopulate(),
          SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Managed endpoints',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurface,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              IconButton(
                onPressed: _loading ? null : _load,
                icon: Icon(
                  Icons.refresh,
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
            ],
          ),
          if (_error != null)
            _message('Could not load endpoint port data: $_error'),
          if (_loading && _agents.isEmpty)
            Center(
              child: Padding(
                padding: EdgeInsets.all(30),
                child: CircularProgressIndicator(),
              ),
            ),
          if (!_loading && _agents.isEmpty)
            _message(
              "No endpoint agent is enrolled. This page cannot read another computer's virtual adapters or listening ports through network discovery alone. Install and enroll the TwinGuard endpoint agent on the server or workstation to collect this information.",
            ),
          ..._agents.map(
            (raw) => _agentCard(Map<String, dynamic>.from(raw as Map)),
          ),
        ],
      ),
    );
  }

  Widget _notice() => Container(
    width: double.infinity,
    padding: EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
    ),
    child: Text(
      'A virtual interface is a software network adapter on an enrolled endpoint. A listening port is a TCP/UDP service socket. These are endpoint observations, not physical switch-port states. Only supported endpoint network interfaces are displayed.',
      style: TextStyle(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
        fontSize: 12,
        height: 1.5,
      ),
    ),
  );

  Widget _howToPopulate() => Container(
    width: double.infinity,
    padding: EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainer,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Why this section may be empty',
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurface,
            fontWeight: FontWeight.w700,
            fontSize: 13,
          ),
        ),
        SizedBox(height: 6),
        Text(
          '1. Enroll the endpoint agent on each server/workstation.  2. Keep the agent service running and connected to TwinGuard.  3. Refresh after the next telemetry check-in. A LAN scan cannot enumerate remote host sockets.',
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            fontSize: 11,
            height: 1.5,
          ),
        ),
        SizedBox(height: 6),
        Text(
          'For physical switch ports, connect a managed-switch SNMP/API integration. Endpoint agents cannot report switch chassis port state.',
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            fontSize: 11,
            height: 1.5,
          ),
        ),
      ],
    ),
  );

  Widget _agentCard(Map<String, dynamic> agent) {
    final virtuals = agent['virtual_interfaces'] as List<dynamic>? ?? [];
    final ports = agent['listening_ports'] as List<dynamic>? ?? [];
    final physical =
        agent['physical_or_unclassified_interfaces'] as List<dynamic>? ?? [];
    return Container(
      width: double.infinity,
      margin: EdgeInsets.only(bottom: 12),
      padding: EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            agent['hostname']?.toString() ?? 'Endpoint',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurface,
              fontWeight: FontWeight.w700,
              fontSize: 15,
            ),
          ),
          SizedBox(height: 4),
          Text(
            'Last telemetry: ${agent['collected_at'] ?? 'Not received'}',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 10,
            ),
          ),
          SizedBox(height: 12),
          if (agent['data_available'] != true)
            _small(
              'No endpoint snapshot has been received yet. The agent must complete its first check-in.',
            ),
          _sectionTitle('Virtual adapters (${virtuals.length})'),
          if (virtuals.isEmpty && agent['data_available'] == true)
            _small(
              'No virtual adapters were identified in the latest snapshot. This is a valid result, not a collection error.',
            ),
          ...virtuals.map(
            (item) => _interfaceRow(Map<String, dynamic>.from(item as Map)),
          ),
          SizedBox(height: 10),
          _sectionTitle(
            'Physical / other endpoint interfaces (${physical.length})',
          ),
          ...physical.map(
            (item) => _interfaceRow(Map<String, dynamic>.from(item as Map)),
          ),
          SizedBox(height: 10),
          _sectionTitle('Listening TCP/UDP ports (${ports.length})'),
          if (ports.isEmpty)
            _small('No listening or bound sockets were reported.'),
          ...ports.map(
            (item) => _portRow(Map<String, dynamic>.from(item as Map)),
          ),
        ],
      ),
    );
  }

  Widget _sectionTitle(String value) => Padding(
    padding: EdgeInsets.only(bottom: 7),
    child: Text(
      value,
      style: TextStyle(
        color: Theme.of(context).colorScheme.primary,
        fontSize: 12,
        fontWeight: FontWeight.w700,
      ),
    ),
  );
  Widget _interfaceRow(Map<String, dynamic> item) {
    final addresses = (item['addresses'] as List<dynamic>? ?? [])
        .map((e) => (e as Map)['address'])
        .where((e) => e != null)
        .join(', ');
    return Padding(
      padding: EdgeInsets.only(bottom: 6),
      child: Text(
        '${item['name']} Â· ${item['virtual_type'] ?? (item['is_up'] == true ? 'interface up' : 'interface down')} Â· ${addresses.isEmpty ? 'No address' : addresses}',
        style: TextStyle(
          color: Theme.of(context).colorScheme.onSurface,
          fontSize: 11,
        ),
      ),
    );
  }

  Widget _portRow(Map<String, dynamic> item) {
    final address = item['local_address'] as Map<String, dynamic>? ?? {};
    return Padding(
      padding: EdgeInsets.only(bottom: 6),
      child: Text(
        '${item['protocol']?.toString().toUpperCase()} ${address['ip']}:${address['port']} Â· ${item['process_name'] ?? 'service name unavailable'} Â· ${item['state']}',
        style: TextStyle(
          color: Theme.of(context).colorScheme.onSurface,
          fontSize: 11,
        ),
      ),
    );
  }

  Widget _small(String value) => Padding(
    padding: EdgeInsets.only(bottom: 6),
    child: Text(
      value,
      style: TextStyle(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
        fontSize: 11,
      ),
    ),
  );
  Widget _message(String value) => Container(
    width: double.infinity,
    margin: EdgeInsets.only(bottom: 12),
    padding: EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainer,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
    ),
    child: Text(
      value,
      style: TextStyle(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
        fontSize: 12,
      ),
    ),
  );
}
