import 'dart:async';

import 'package:flutter/material.dart';

import '../../services/device_api.dart';
import '../../services/security_api.dart';
import '../../widgets/page_frame.dart';

class DashboardPage extends StatefulWidget {
  const DashboardPage({super.key});

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  final DeviceApiClient _deviceApi = DeviceApiClient();
  final SecurityApiClient _securityApi = SecurityApiClient();
  Timer? _timer;
  List<NetworkRecord> _networks = [];
  List<DeviceRecord> _devices = [];
  int _threatCount = 0;
  bool _loading = true;
  String? _error;
  DateTime? _updatedAt;

  @override
  void initState() {
    super.initState();
    _refresh();
    _timer = Timer.periodic(
      Duration(seconds: 15),
      (_) => _refresh(silent: true),
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    _deviceApi.close();
    _securityApi.close();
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
        _deviceApi.listNetworks(),
        _securityApi.getFindings(),
      ]);

      if (!mounted) return;

      final networks = results[0] as List<NetworkRecord>;
      final security = results[1] as SecurityFindingsResponse;

      // Only networks currently detected by the backend are eligible.
      final connectedNetworks = networks
          .where((network) => network.connectedNow)
          .toList();

      // Fetch devices separately for each currently connected network.
      final deviceGroups = await Future.wait(
        connectedNetworks.map(
          (network) => _deviceApi.listDevices(networkId: network.id),
        ),
      );

      final devices = deviceGroups.expand((group) => group).toList();

      if (!mounted) return;

      setState(() {
        _networks = networks;
        _devices = devices;
        _threatCount = security.findings.length;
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
    final active = _devices
        .where((item) => item.status.toLowerCase() == 'active')
        .length;
    return PageFrame(
      title: 'Network Overview',
      subtitle:
          'Live inventory from your discovered networks and enrolled endpoints.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _welcomePanel(),
          SizedBox(height: 22),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Live infrastructure',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurface,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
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
          if (_error != null) _errorPanel(),
          if (_loading && _updatedAt == null)
            Padding(
              padding: EdgeInsets.all(28),
              child: Center(child: CircularProgressIndicator()),
            )
          else ...[
            LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth >= 950
                    ? (constraints.maxWidth - 36) / 4
                    : constraints.maxWidth >= 560
                    ? (constraints.maxWidth - 12) / 2
                    : constraints.maxWidth;
                return Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    SizedBox(
                      width: width,
                      child: _MetricCard(
                        title: 'Discovered devices',
                        value: '${_devices.length}',
                        detail: 'Saved device records',
                        icon: Icons.devices_rounded,
                      ),
                    ),
                    SizedBox(
                      width: width,
                      child: _MetricCard(
                        title: 'Active devices',
                        value: '$active',
                        detail: 'Recent positive reachability',
                        icon: Icons.wifi_rounded,
                      ),
                    ),
                    SizedBox(
                      width: width,
                      child: _MetricCard(
                        title: 'Known networks',
                        value: '${_networks.length}',
                        detail: 'Networks in local inventory',
                        icon: Icons.hub_rounded,
                      ),
                    ),
                    SizedBox(
                      width: width,
                      child: _MetricCard(
                        title: 'Security findings',
                        value: '$_threatCount',
                        detail: _threatCount == 0
                            ? 'No current rule matches'
                            : 'Require investigation',
                        icon: Icons.shield_rounded,
                      ),
                    ),
                  ],
                );
              },
            ),
            SizedBox(height: 25),
            Text(
              'Discovered network devices',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurface,
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
            SizedBox(height: 10),
            if (_devices.isEmpty && _error != null && _updatedAt == null)
              _inventoryUnavailable()
            else if (_devices.isEmpty)
              _emptyDevices()
            else
              ..._devices.map(_deviceCard),
            SizedBox(height: 15),
            Text(
              _updatedAt == null
                  ? 'Waiting for data'
                  : 'Last updated ${TimeOfDay.fromDateTime(_updatedAt!).format(context)} · automatic refresh every 15 seconds',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontSize: 10,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _welcomePanel() => Container(
    width: double.infinity,
    padding: EdgeInsets.all(21),
    decoration: BoxDecoration(
      gradient: LinearGradient(colors: [Color(0xFF18364A), Color(0xFF14243B)]),
      borderRadius: BorderRadius.circular(17),
      border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'TwinGuard Edge',
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w800,
            color: Theme.of(context).colorScheme.onSurface,
          ),
        ),
        SizedBox(height: 7),
        Text(
          'Your dashboard displays records collected by network discovery and authenticated endpoint agents. No sample devices or fabricated threat counts are inserted.',
          style: TextStyle(
            height: 1.5,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            fontSize: 12,
          ),
        ),
      ],
    ),
  );

  Widget _errorPanel() => Container(
    width: double.infinity,
    margin: EdgeInsets.only(bottom: 12),
    padding: EdgeInsets.all(13),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainer,
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: Color(0xFFB96A57)),
    ),
    child: Text(
      'Could not load live inventory: $_error',
      style: TextStyle(
        color: Theme.of(context).colorScheme.onSurface,
        fontSize: 12,
      ),
    ),
  );

  Widget _inventoryUnavailable() => Container(
    width: double.infinity,
    padding: EdgeInsets.all(22),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainer,
      borderRadius: BorderRadius.circular(13),
      border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
    ),
    child: Text(
      'Device inventory is unavailable until the backend connection is restored. This is not an empty-network result.',
      textAlign: TextAlign.center,
      style: TextStyle(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
        fontSize: 11,
        height: 1.5,
      ),
    ),
  );

  Widget _emptyDevices() => Container(
    width: double.infinity,
    padding: EdgeInsets.all(22),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainer,
      borderRadius: BorderRadius.circular(13),
      border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
    ),
    child: Column(
      children: [
        Icon(
          Icons.devices_other_rounded,
          size: 36,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
        SizedBox(height: 9),
        Text(
          'No discovered devices yet',
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurface,
            fontWeight: FontWeight.w700,
          ),
        ),
        SizedBox(height: 5),
        Text(
          'Open Devices and scan an eligible local network to populate this list.',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            fontSize: 11,
          ),
        ),
      ],
    ),
  );

  Widget _deviceCard(DeviceRecord device) {
    final ipList = device.interfaces
        .map((item) => item.ipAddress)
        .whereType<String>()
        .toSet()
        .toList();
    final macList = device.interfaces
        .map((item) => item.macAddress)
        .whereType<String>()
        .toSet()
        .toList();
    final network = _networks
        .where((item) => item.id == device.networkId)
        .firstOrNull;
    final statusColor = device.status.toLowerCase() == 'active'
        ? Color(0xFF57C99A)
        : Theme.of(context).colorScheme.onSurfaceVariant;
    return Container(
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
          Icon(Icons.devices_rounded, color: statusColor, size: 22),
          SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  device.hostname?.isNotEmpty == true
                      ? device.hostname!
                      : 'Unknown hostname',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurface,
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
                SizedBox(height: 4),
                Text(
                  'IP: ${ipList.isEmpty ? 'Unavailable' : ipList.join(', ')}',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    fontSize: 11,
                  ),
                ),
                if (macList.isNotEmpty)
                  Text(
                    'MAC: ${macList.join(', ')}',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                      fontSize: 10,
                    ),
                  ),
                Text(
                  'Network: ${network?.name ?? 'Not linked'} · Type: ${device.deviceType}',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    fontSize: 10,
                  ),
                ),
              ],
            ),
          ),
          Text(
            device.status.toUpperCase(),
            style: TextStyle(
              color: statusColor,
              fontSize: 9,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

extension _FirstOrNull<T> on Iterable<T> {
  T? get firstOrNull {
    final iterator = this.iterator;
    return iterator.moveNext() ? iterator.current : null;
  }
}

class _MetricCard extends StatelessWidget {
  final String title;
  final String value;
  final String detail;
  final IconData icon;
  const _MetricCard({
    required this.title,
    required this.value,
    required this.detail,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) => Container(
    padding: EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainer,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: Theme.of(context).colorScheme.primary, size: 20),
        SizedBox(height: 14),
        Text(
          value,
          style: TextStyle(
            fontSize: 27,
            fontWeight: FontWeight.w800,
            color: Theme.of(context).colorScheme.onSurface,
          ),
        ),
        SizedBox(height: 4),
        Text(
          title,
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurface,
            fontWeight: FontWeight.w600,
            fontSize: 12,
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
  );
}
