import 'dart:async';

import 'package:flutter/material.dart';

import '../../services/endpoint_api.dart';
import '../../widgets/page_frame.dart';

class EndpointSecurityPage extends StatefulWidget {
  const EndpointSecurityPage({super.key});
  @override
  State<EndpointSecurityPage> createState() => _EndpointSecurityPageState();
}

class _EndpointSecurityPageState extends State<EndpointSecurityPage> {
  final EndpointApiClient _api = EndpointApiClient();
  List<EndpointAgentRecord> _agents = [];
  String? _selectedAgentId;
  Map<String, dynamic>? _snapshot;
  bool _loading = true;
  bool _snapshotLoading = false;
  String? _error;
  Timer? _refreshTimer;

  @override
  void initState() {
    super.initState();
    _loadAgents();
    _refreshTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted && !_loading && !_snapshotLoading) _loadAgents();
    });
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _api.close();
    super.dispose();
  }

  Future<void> _loadAgents() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final agents = await _api.listAgents();
      if (!mounted) return;
      setState(() {
        _agents = agents;
        _selectedAgentId ??= agents.isEmpty ? null : agents.first.id;
        _loading = false;
      });
      if (_selectedAgentId != null) await _loadSnapshot(_selectedAgentId!);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _loading = false;
      });
    }
  }

  Future<void> _loadSnapshot(String agentId) async {
    final agent = _agents.where((item) => item.id == agentId).firstOrNull;
    if (agent != null && !agent.hasSnapshot) {
      setState(() {
        _snapshot = null;
        _snapshotLoading = false;
        _selectedAgentId = agentId;
        _error = null;
      });
      return;
    }
    setState(() {
      _snapshotLoading = true;
      _snapshot = null;
      _selectedAgentId = agentId;
      _error = null;
    });
    try {
      final result = await _api.getSnapshot(agentId);
      if (!mounted) return;
      setState(() {
        _snapshot = result;
        _snapshotLoading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _snapshotLoading = false;
        _error = error.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final payload = _snapshot?['payload'] as Map<String, dynamic>? ?? {};
    final host = payload['host'] as Map<String, dynamic>? ?? {};
    final interfaces = payload['network_interfaces'] as List<dynamic>? ?? [];
    final addresses = <String>{};
    for (final raw in interfaces) {
      if (raw is! Map) continue;
      final name = raw['name']?.toString().toLowerCase() ?? '';
      if (_isHyperV(name)) continue;
      final entries = raw['addresses'] as List<dynamic>? ?? [];
      for (final addressRaw in entries) {
        if (addressRaw is! Map) continue;
        final address = addressRaw['address']?.toString();
        if (address != null &&
            address.isNotEmpty &&
            address != '127.0.0.1' &&
            address != '::1') {
          addresses.add(address);
        }
      }
    }
    final selected = _agents
        .where((item) => item.id == _selectedAgentId)
        .firstOrNull;

    return PageFrame(
      title: 'Endpoint Security',
      subtitle:
          'Managed server identity, assigned network addresses and endpoint security coverage.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Managed servers & endpoints',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              IconButton(
                onPressed: _loading ? null : _loadAgents,
                icon: const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
          if (_loading) const LinearProgressIndicator(),
          if (_error != null) _message(_error!, isError: true),
          if (!_loading && _agents.isEmpty)
            _message(
              'No endpoint agents are enrolled. Install the TwinGuard endpoint agent on the server or workstation you want to monitor. Network discovery alone cannot provide endpoint-level process or service evidence.',
            ),
          ..._agents.map(_agentTile),
          if (_snapshotLoading)
            const Padding(
              padding: EdgeInsets.all(16),
              child: LinearProgressIndicator(),
            ),
          if (selected != null && _snapshot == null && !_snapshotLoading)
            _message(
              'This endpoint is enrolled, but it has not submitted a telemetry snapshot yet. Check that the endpoint agent is running and can reach the TwinGuard backend.',
            ),
          if (_snapshot != null) ...[
            const SizedBox(height: 18),
            _section('Endpoint identity'),
            _identityCard(selected, host, addresses.toList()..sort()),
            const SizedBox(height: 18),
            _section('Network addresses'),
            if (addresses.isEmpty)
              _message(
                'No non-loopback IP addresses were reported in the latest endpoint snapshot.',
              ),
            if (addresses.isNotEmpty)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: addresses
                    .map(
                      (ip) => Chip(
                        avatar: const Icon(Icons.lan_outlined, size: 15),
                        label: Text(ip),
                      ),
                    )
                    .toList(),
              ),
            const SizedBox(height: 18),
            _section('Security visibility'),
            _message(
              'Endpoint identity and address information are shown here. Detailed security alerts are displayed in Security Intelligence only when the detection engine has supporting evidence. Routine process IDs and full process lists are intentionally hidden from this view.',
            ),
            _message(
              'Latest snapshot: ${_snapshot?['collected_at'] ?? 'timestamp unavailable'} · This is the most recently received snapshot, not a continuous event history.',
            ),
          ],
        ],
      ),
    );
  }

  bool _isHyperV(String name) => [
    'vethernet',
    'hyper-v',
    'hyperv',
    'default switch',
    'vmswitch',
  ].any((marker) => name.contains(marker));

  Widget _agentTile(EndpointAgentRecord agent) {
    final selected = agent.id == _selectedAgentId;
    return Card(
      color: selected
          ? Theme.of(context).colorScheme.surfaceContainerHighest
          : Theme.of(context).colorScheme.surfaceContainer,
      child: ListTile(
        leading: Icon(
          Icons.dns_rounded,
          color: Theme.of(context).colorScheme.primary,
        ),
        title: Text(
          agent.hostname,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          '${agent.operatingSystem} ${agent.osRelease} · ${agent.status} · ${agent.hasSnapshot ? 'Address telemetry received' : 'Waiting for telemetry'}',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: () => _loadSnapshot(agent.id),
      ),
    );
  }

  Widget _identityCard(
    EndpointAgentRecord? agent,
    Map<String, dynamic> host,
    List<String> addresses,
  ) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(15),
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
              Icons.dns_outlined,
              color: Theme.of(context).colorScheme.primary,
              size: 23,
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Text(
                host['hostname']?.toString() ??
                    agent?.hostname ??
                    'Managed endpoint',
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        _detailLine(
          'Operating system',
          '${host['operating_system'] ?? agent?.operatingSystem ?? 'Unknown'} ${host['os_release'] ?? agent?.osRelease ?? ''}',
        ),
        _detailLine(
          'Architecture',
          host['architecture']?.toString() ?? agent?.architecture ?? 'Unknown',
        ),
        _detailLine('Agent status', agent?.status ?? 'Unknown'),
        _detailLine(
          'Assigned IPs',
          addresses.isEmpty ? 'Not reported' : addresses.join(', '),
        ),
      ],
    ),
  );

  Widget _detailLine(String label, String value) => Padding(
    padding: const EdgeInsets.only(top: 7),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 115,
          child: Text(
            label,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        Expanded(
          child: SelectableText(
            value,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      ],
    ),
  );
  Widget _section(String title) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Text(
      title,
      style: Theme.of(
        context,
      ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
    ),
  );
  Widget _message(String text, {bool isError = false}) => Container(
    width: double.infinity,
    margin: const EdgeInsets.only(top: 10),
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainer,
      borderRadius: BorderRadius.circular(11),
      border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
    ),
    child: Text(
      text,
      style: TextStyle(
        color: isError
            ? Colors.orange
            : Theme.of(context).colorScheme.onSurfaceVariant,
        fontSize: 12,
        height: 1.5,
      ),
    ),
  );
}

extension _FirstOrNull<T> on Iterable<T> {
  T? get firstOrNull {
    final iterator = this.iterator;
    return iterator.moveNext() ? iterator.current : null;
  }
}
