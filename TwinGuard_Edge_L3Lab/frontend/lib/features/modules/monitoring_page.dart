import 'dart:async';

import 'package:flutter/material.dart';

import '../../services/device_api.dart';
import '../../widgets/page_frame.dart';

class MonitoringPage extends StatefulWidget {
  const MonitoringPage({super.key});

  @override
  State<MonitoringPage> createState() => _MonitoringPageState();
}

class _MonitoringPageState extends State<MonitoringPage> {
  final DeviceApiClient _api = DeviceApiClient();
  Timer? _timer;
  List<LocalNetworkCandidate> _interfaces = [];
  List<NetworkRecord> _savedNetworks = [];
  Map<String, dynamic> _connection = {};
  bool _loading = true;
  String? _error;
  DateTime? _updatedAt;

  @override
  void initState() {
    super.initState();
    _refresh();
    _timer = Timer.periodic(
      Duration(seconds: 20),
      (_) => _refresh(silent: true),
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    _api.close();
    super.dispose();
  }

  Future<void> _refresh({bool silent = false}) async {
    if (!mounted) return;
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final results = await Future.wait([
        _api.listLocalNetworks(),
        _api.checkMonitoringConnection(),
        _api.listNetworks(),
      ]);
      if (!mounted) return;
      setState(() {
        _interfaces = results[0] as List<LocalNetworkCandidate>;
        _connection = results[1] as Map<String, dynamic>;
        _savedNetworks = results[2] as List<NetworkRecord>;
        _updatedAt = DateTime.now();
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
    final tracked = _connection['interfaces'] as List<dynamic>? ?? [];
    final state = _connection['status']?.toString() ?? 'unknown';
    return PageFrame(
      title: 'Live Monitoring',
      subtitle:
          'Current local network interfaces and saved monitoring connections.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: double.infinity,
            padding: EdgeInsets.all(17),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainer,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
            ),
            child: Row(
              children: [
                Icon(
                  state == 'connected'
                      ? Icons.wifi_rounded
                      : Icons.wifi_off_rounded,
                  color: state == 'connected'
                      ? Color(0xFF57C99A)
                      : Theme.of(context).colorScheme.onSurfaceVariant,
                  size: 26,
                ),
                SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _connection['monitoring_connected'] == true
                            ? 'Saved monitoring interface connected'
                            : state == 'not_configured'
                            ? 'No saved monitoring interface'
                            : 'Monitoring interface not connected',
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onSurface,
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                        ),
                      ),
                      SizedBox(height: 4),
                      Text(
                        'Connection state: $state',
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: _loading ? null : () => _refresh(),
                  icon: Icon(
                    Icons.refresh_rounded,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
              ],
            ),
          ),
          if (_error != null)
            Padding(
              padding: EdgeInsets.only(top: 12),
              child: Text(
                'Monitoring API error: $_error',
                style: TextStyle(color: Color(0xFFFFB45C), fontSize: 12),
              ),
            ),
          SizedBox(height: 22),
          Text(
            'Available local interfaces',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurface,
              fontWeight: FontWeight.w700,
              fontSize: 17,
            ),
          ),
          SizedBox(height: 10),
          if (_loading && _updatedAt == null)
            Center(
              child: Padding(
                padding: EdgeInsets.all(25),
                child: CircularProgressIndicator(),
              ),
            )
          else if (_interfaces.isEmpty)
            _empty(
              'No local network interfaces were returned by the operating system.',
            )
          else
            ..._interfaces.map(_interfaceCard),
          SizedBox(height: 22),
          Text(
            'Saved networks · available from any signed-in device',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurface,
              fontWeight: FontWeight.w700,
              fontSize: 17,
            ),
          ),
          SizedBox(height: 10),
          if (_savedNetworks.isNotEmpty)
            ..._savedNetworks.map(_savedNetworkCard)
          else if (tracked.isEmpty)
            _empty(
              'No network interface has been registered by a discovery scan yet. Open Devices and scan an eligible network first.',
            )
          else
            ...tracked.map(
              (item) => _trackedCard(Map<String, dynamic>.from(item as Map)),
            ),
          SizedBox(height: 12),
          Text(
            'This view verifies interface connectivity. It does not claim packet-level traffic analysis or router/SNMP telemetry.',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 11,
              height: 1.45,
            ),
          ),
          if (_updatedAt != null)
            Padding(
              padding: EdgeInsets.only(top: 7),
              child: Text(
                'Updated ${TimeOfDay.fromDateTime(_updatedAt!).format(context)} · refreshes every 20 seconds',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  fontSize: 10,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _interfaceCard(LocalNetworkCandidate item) => _card(
    title: item.interfaceName,
    subtitle: '${item.ipAddress} · ${item.cidr}',
    detail:
        'SSID: ${item.ssid ?? 'Not available'} · MAC: ${item.macAddress ?? 'Not available'}',
    status: item.isUp ? 'UP' : 'DOWN',
    good: item.isUp,
  );

  Widget _trackedCard(Map<String, dynamic> item) => _card(
    title: item['network_name']?.toString() ?? 'Saved network',
    subtitle:
        '${item['interface_name'] ?? 'Interface unavailable'} · ${item['cidr'] ?? 'CIDR unavailable'}',
    detail:
        'SSID: ${item['ssid'] ?? 'Not available'} · Current IP: ${item['current_ip'] ?? 'Not connected'}',
    status: item['connected'] == true ? 'CONNECTED' : 'DISCONNECTED',
    good: item['connected'] == true,
  );

  Widget _savedNetworkCard(NetworkRecord network) => Container(
    width: double.infinity,
    margin: const EdgeInsets.only(bottom: 9),
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(color: Theme.of(context).colorScheme.surfaceContainer, borderRadius: BorderRadius.circular(12), border: Border.all(color: Theme.of(context).colorScheme.outlineVariant)),
    child: Row(children: [
      Icon(Icons.lan_rounded, color: network.connectedNow ? const Color(0xFF57C99A) : Theme.of(context).colorScheme.onSurfaceVariant),
      const SizedBox(width: 10),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(network.name, style: const TextStyle(fontWeight: FontWeight.w700)),
        Text('${network.cidr ?? 'CIDR unavailable'} · Gateway ${network.gatewayIp ?? 'not set'}', style: Theme.of(context).textTheme.bodySmall),
        Text(network.connectedNow ? 'Connected on this server' : 'Saved history · currently away', style: Theme.of(context).textTheme.labelSmall),
      ])),
      IconButton(tooltip: 'Rename saved network', onPressed: () => _editNetwork(network), icon: const Icon(Icons.edit_outlined)),
      IconButton(tooltip: 'Remove saved network', onPressed: () => _deleteNetwork(network), icon: Icon(Icons.delete_outline, color: Theme.of(context).colorScheme.error)),
    ]),
  );

  Future<void> _editNetwork(NetworkRecord network) async {
    final name = TextEditingController(text: network.name);
    final cidr = TextEditingController(text: network.cidr ?? '');
    final gateway = TextEditingController(text: network.gatewayIp ?? '');
    final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(title: const Text('Edit saved network'), content: Column(mainAxisSize: MainAxisSize.min, children: [TextField(controller: name, decoration: const InputDecoration(labelText: 'Name')), TextField(controller: cidr, decoration: const InputDecoration(labelText: 'CIDR')), TextField(controller: gateway, decoration: const InputDecoration(labelText: 'Gateway IP'))]), actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save'))]));
    if (ok == true) {
      try {
        await _api.updateNetwork(network.id, name: name.text.trim(), cidr: cidr.text.trim(), gatewayIp: gateway.text.trim().isEmpty ? null : gateway.text.trim());
        await _refresh();
      } catch (error) { if (mounted) setState(() => _error = error.toString()); }
    }
    name.dispose(); cidr.dispose(); gateway.dispose();
  }

  Future<void> _deleteNetwork(NetworkRecord network) async {
    final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(title: const Text('Remove saved network?'), content: Text('This removes ${network.name} and its associated inventory history from the backend.'), actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Remove'))]));
    if (ok != true) return;
    try { await _api.deleteNetwork(network.id); await _refresh(); } catch (error) { if (mounted) setState(() => _error = error.toString()); }
  }

  Widget _card({
    required String title,
    required String subtitle,
    required String detail,
    required String status,
    required bool good,
  }) => Container(
    width: double.infinity,
    margin: EdgeInsets.only(bottom: 9),
    padding: EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainer,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          Icons.lan_rounded,
          color: good
              ? Color(0xFF57C99A)
              : Theme.of(context).colorScheme.onSurfaceVariant,
          size: 21,
        ),
        SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurface,
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                ),
              ),
              SizedBox(height: 4),
              Text(
                subtitle,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  fontSize: 11,
                ),
              ),
              SizedBox(height: 4),
              Text(
                detail,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  fontSize: 10,
                ),
              ),
            ],
          ),
        ),
        Text(
          status,
          style: TextStyle(
            color: good
                ? Color(0xFF57C99A)
                : Theme.of(context).colorScheme.onSurfaceVariant,
            fontSize: 9,
            fontWeight: FontWeight.w800,
          ),
        ),
      ],
    ),
  );

  Widget _empty(String text) => Container(
    width: double.infinity,
    padding: EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainer,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
    ),
    child: Text(
      text,
      style: TextStyle(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
        fontSize: 11,
        height: 1.5,
      ),
    ),
  );
}
