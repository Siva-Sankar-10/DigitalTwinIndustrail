import 'package:flutter/material.dart';

import '../../services/auth_session.dart';
import '../../services/device_api.dart';
import '../../widgets/page_frame.dart';

extension _IterableFirstOrNull<E> on Iterable<E> {
  E? get firstOrNull {
    final iterator = this.iterator;
    return iterator.moveNext() ? iterator.current : null;
  }
}

class DeviceInventoryPage extends StatefulWidget {
  const DeviceInventoryPage({super.key});

  @override
  State<DeviceInventoryPage> createState() => _DeviceInventoryPageState();
}

class _DeviceInventoryPageState extends State<DeviceInventoryPage> {
  final DeviceApiClient _api = DeviceApiClient();
  final TextEditingController _searchController = TextEditingController();
  List<NetworkRecord> _networks = [];
  List<DeviceRecord> _devices = [];

  String? _selectedNetworkId;
  String _statusFilter = 'all';

  bool _loading = true;
  bool _savingDevice = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  @override
  void dispose() {
    _api.close();
    _searchController.dispose();
    super.dispose();
  }

  NetworkRecord? get _selectedNetworkRecord {
    for (final network in _networks) {
      if (network.id == _selectedNetworkId) return network;
    }
    return null;
  }

  Future<void> _loadData() async {
    if (!mounted) return;

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final networks = await _api.listNetworks();
      var selectedNetworkId = _selectedNetworkId;
      if (!networks.any((item) => item.id == selectedNetworkId)) {
        selectedNetworkId = networks
            .where((item) => item.connectedNow)
            .map((item) => item.id)
            .firstOrNull ??
            networks.firstOrNull?.id;
      }

      final selectedRecord = networks
          .where((item) => item.id == selectedNetworkId)
          .firstOrNull;
      final devices = selectedRecord == null
          ? <DeviceRecord>[]
          : await _api.listDevices(networkId: selectedRecord.id);
      if (!mounted) return;

      setState(() {
        _networks = networks;
        _selectedNetworkId = selectedNetworkId;
        _devices = devices;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;

      setState(() {
        _loading = false;
        _error = error.toString();
      });
    }
  }

  List<DeviceRecord> get _filteredDevices {
    final search = _searchController.text.trim().toLowerCase();

    return _devices.where((device) {
      final statusMatches = _statusFilter == 'all' ||
          device.status.toLowerCase() == _statusFilter;

      final searchable = [
        device.hostname ?? '',
        device.vendor ?? '',
        device.deviceType,
        ...device.interfaces.map((item) => item.ipAddress ?? ''),
        ...device.interfaces.map((item) => item.macAddress ?? ''),
      ].join(' ').toLowerCase();

      return statusMatches && searchable.contains(search);
    }).toList();
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _addDeviceManually() async {
    final network = _selectedNetworkRecord;
    if (network == null || network.cidr == null) {
      _showMessage('Select a saved network with a private CIDR first.');
      return;
    }
    final ipController = TextEditingController();
    final hostnameController = TextEditingController();
    var deviceType = 'unknown';
    final input = await showDialog<Map<String, String>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Add one device by IP'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Saved network: ${network.name} · ${network.cidr}'),
                const SizedBox(height: 12),
                TextField(
                  controller: ipController,
                  keyboardType: TextInputType.url,
                  decoration: const InputDecoration(labelText: 'Private device IP'),
                ),
                TextField(
                  controller: hostnameController,
                  decoration: const InputDecoration(labelText: 'Name (optional)'),
                ),
                DropdownButtonFormField<String>(
                  initialValue: deviceType,
                  decoration: const InputDecoration(labelText: 'Device type'),
                  items: const [
                    DropdownMenuItem(value: 'router', child: Text('Router / gateway')),
                    DropdownMenuItem(value: 'switch', child: Text('Switch')),
                    DropdownMenuItem(value: 'server', child: Text('Server')),
                    DropdownMenuItem(value: 'workstation', child: Text('Workstation')),
                    DropdownMenuItem(value: 'unknown', child: Text('Other')),
                  ],
                  onChanged: (value) => setDialogState(() => deviceType = value ?? 'unknown'),
                ),
                const SizedBox(height: 10),
                const Text('TwinGuard sends one ICMP echo to this IP only. It does not scan the subnet or read router tables.'),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancel')),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, {
                'ip': ipController.text.trim(),
                'hostname': hostnameController.text.trim(),
                'type': deviceType,
              }),
              child: const Text('Ping and add'),
            ),
          ],
        ),
      ),
    );
    final ip = ipController.text.trim();
    final hostname = hostnameController.text.trim();
    ipController.dispose();
    hostnameController.dispose();
    if (input == null || ip.isEmpty) return;

    setState(() {
      _savingDevice = true;
      _error = null;
    });
    try {
      final result = await _api.addDeviceByIcmp(
        networkId: network.id,
        ipAddress: ip,
        hostname: hostname.isEmpty ? null : hostname,
        deviceType: input['type'] ?? 'unknown',
      );
      await _loadData();
      if (mounted) {
        _showMessage(result.icmpReachable
            ? 'ICMP reply received from $ip. Device added untrusted.'
            : 'No ICMP reply from $ip. Device saved as offline/unverified; trust it only after review.');
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _savingDevice = false);
    }
  }

  Future<void> _changeTrust(DeviceRecord device) async {
    final makeTrusted = device.trustState != 'trusted';
    try {
      final updated = await _api.setDeviceTrust(device.id, trusted: makeTrusted);
      if (!mounted) return;
      setState(() {
        _devices = _devices.map((item) => item.id == updated.id ? updated : item).toList();
      });
      _showMessage(makeTrusted ? 'Device trusted. Management eligibility enabled.' : 'Device marked untrusted. Management eligibility removed.');
    } catch (error) {
      if (mounted) _showMessage('Could not update trust: $error');
    }
  }

  @override
  Widget build(BuildContext context) {
    final selectedRecord = _selectedNetworkRecord;
    final isHistorical = selectedRecord != null && !selectedRecord.connectedNow;
    final devices = _filteredDevices;

    return PageFrame(
      title: 'Managed Devices',
      subtitle: 'Add devices one at a time by private IP. No subnet discovery is run.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SavedNetworkSelector(
            networks: _networks,
            selectedNetworkId: _selectedNetworkId,
            onChanged: (value) async {
              setState(() {
                _selectedNetworkId = value;
                _statusFilter = 'all';
                _loading = true;
              });
              try {
                final devices = value == null
                    ? <DeviceRecord>[]
                    : await _api.listDevices(networkId: value);
                if (!mounted) return;
                setState(() {
                  _devices = devices;
                  _loading = false;
                });
              } catch (error) {
                if (!mounted) return;
                setState(() {
                  _error = error.toString();
                  _loading = false;
                });
              }
            },
          ),
          if (selectedRecord != null) ...[
            SizedBox(height: 10),
            _NetworkHistoryDetails(network: selectedRecord),
          ],
          SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              OutlinedButton.icon(
                onPressed: _loading ? null : _loadData,
                icon: Icon(Icons.refresh_rounded, size: 17),
                label: Text('Refresh devices'),
              ),
              FilledButton.icon(
                onPressed: _savingDevice || _loading ? null : _addDeviceManually,
                icon: _savingDevice ? SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2)) : Icon(Icons.add_link_rounded, size: 18),
                label: Text(_savingDevice ? 'Checking one IP…' : 'Add device by IP'),
              ),
            ],
          ),
          SizedBox(height: 20),
          if (_error != null)
            _StatusPanel(
              title: 'Connection or discovery error',
              message: _error!,
              onRetry: _loadData,
            ),
          SizedBox(height: 20),
          Text(
            selectedRecord == null ? 'Devices' : '${selectedRecord.name} · Devices',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurface,
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
          ),
          SizedBox(height: 12),
          if (!_loading && _error == null)
            DropdownButtonFormField<String>(
              initialValue: _statusFilter,
              decoration: InputDecoration(
                labelText: 'Filter by lifecycle status',
                filled: true,
              ),
              items: isHistorical
                  ? [
                      DropdownMenuItem(
                        value: 'all',
                        child: Text('All last-known statuses'),
                      ),
                      DropdownMenuItem(
                        value: 'active',
                        child: Text('Last seen active'),
                      ),
                      DropdownMenuItem(
                        value: 'cached',
                        child: Text('Last seen cached'),
                      ),
                    ]
                  : [
                      DropdownMenuItem(
                        value: 'all',
                        child: Text('All statuses'),
                      ),
                      DropdownMenuItem(value: 'active', child: Text('Active')),
                      DropdownMenuItem(value: 'cached', child: Text('Cached')),
                      DropdownMenuItem(value: 'offline', child: Text('Offline / no ICMP reply')),
                      DropdownMenuItem(value: 'unknown', child: Text('Unknown')),
                    ],
              onChanged: (value) {
                if (value != null) {
                  setState(() => _statusFilter = value);
                }
              },
            ),
          SizedBox(height: 12),
          if (_loading)
            Center(
              child: Padding(
                padding: EdgeInsets.all(30),
                child: CircularProgressIndicator(),
              ),
            )
          else if (_error != null)
            SizedBox.shrink()
          else if (devices.isEmpty)
            _EmptyInventory()
          else ...[
            TextField(
              controller: _searchController,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                prefixIcon: Icon(Icons.search_rounded),
                hintText: 'Search hostname, IP, MAC or vendor',
                filled: true,
              ),
            ),
            SizedBox(height: 12),
            Text(
              '${devices.length} devices in selected network',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontSize: 12,
              ),
            ),
            SizedBox(height: 12),
            ...devices.map(
              (device) => Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: _DeviceCard(
                  device: device,
                  historical: isHistorical,
                  canManage: const {'admin', 'network_admin'}.contains(AuthSession.instance.user?['role']),
                  onTrustChanged: () => _changeTrust(device),
                ),
              ),
            ),
          ],
          SizedBox(height: 20),
          Text(
            'ICMP is a reachability signal only. A device can be online while blocking ICMP; routers and switches need a separate read-only SNMPv3 profile for interfaces, routes, and LLDP topology.',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 11,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }
}

class _SavedNetworkSelector extends StatelessWidget {
  final List<NetworkRecord> networks;
  final String? selectedNetworkId;
  final ValueChanged<String?> onChanged;

  const _SavedNetworkSelector({
    required this.networks,
    required this.selectedNetworkId,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final selectedExists = networks.any((item) => item.id == selectedNetworkId);
    return DropdownButtonFormField<String>(
      initialValue: selectedExists ? selectedNetworkId : null,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: 'Current network or previous network history',
        helperText: 'Choose a saved network to view its last scanned devices.',
        filled: true,
      ),
      items: networks.map((network) {
        final state = network.connectedNow ? 'CONNECTED' : 'LAST SCANNED';
        final label =
            '${network.name} · ${network.cidr ?? 'Subnet unknown'} · $state';
        return DropdownMenuItem<String>(
          value: network.id,
          child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
        );
      }).toList(),
      onChanged: onChanged,
    );
  }
}

class _NetworkHistoryDetails extends StatelessWidget {
  final NetworkRecord network;

  const _NetworkHistoryDetails({required this.network});

  @override
  Widget build(BuildContext context) {
    final scannedAt =
        network.lastScanAt?.toLocal().toString() ??
        'No completed scan recorded';
    final state = network.connectedNow
        ? 'Connected now'
        : 'Previous network · historical view';
    return Container(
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
            state,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurface,
              fontWeight: FontWeight.w700,
            ),
          ),
          SizedBox(height: 8),
          _InfoLine(label: 'Last scan', value: scannedAt),
          SizedBox(height: 6),
          _InfoLine(
            label: 'Scan interface',
            value: network.lastScanInterface ?? 'Not recorded',
          ),
          SizedBox(height: 6),
          _InfoLine(
            label: 'Devices in last scan',
            value: network.lastScanDeviceCount?.toString() ?? 'Not recorded',
          ),
          SizedBox(height: 6),
          _InfoLine(
            label: 'Scan status',
            value: network.lastScanStatus ?? 'Not recorded',
          ),
        ],
      ),
    );
  }
}

// Kept as a reusable local-interface panel for the optional discovery workflow.
// ignore: unused_element
class _NetworkSelector extends StatelessWidget {
  final List<LocalNetworkCandidate> networks;
  final String? selectedInterface;
  final ValueChanged<String?> onChanged;

  const _NetworkSelector({
    required this.networks,
    required this.selectedInterface,
    required this.onChanged,
  });

  LocalNetworkCandidate? get selected {
    for (final network in networks) {
      if (network.interfaceName == selectedInterface) {
        return network;
      }
    }
    return null;
  }

  String displayName(LocalNetworkCandidate network) {
    final ssid = network.ssid?.trim();

    if (ssid != null && ssid.isNotEmpty) {
      return ssid;
    }

    return network.interfaceName;
  }

  @override
  Widget build(BuildContext context) {
    final current = selected;

    return Container(
      padding: EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Icon(
                Icons.wifi_find_rounded,
                color: Theme.of(context).colorScheme.primary,
                size: 25,
              ),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Detected Network Interfaces',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: 15),
          if (networks.isEmpty)
            Text(
              'No eligible local IPv4 interfaces detected.',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontSize: 12,
              ),
            )
          else
            DropdownButtonFormField<String>(
              initialValue:
                  networks.any(
                    (item) => item.interfaceName == selectedInterface,
                  )
                  ? selectedInterface
                  : null,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: 'Connected Wi-Fi / Network',
                filled: true,
              ),
              items: networks.map((network) {
                return DropdownMenuItem<String>(
                  value: network.interfaceName,
                  child: Text(
                    displayName(network),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                );
              }).toList(),
              onChanged: onChanged,
            ),
          if (current != null) ...[
            SizedBox(height: 16),
            _InfoLine(
              label: 'Wi-Fi name',
              value: current.ssid?.trim().isNotEmpty == true
                  ? current.ssid!.trim()
                  : 'SSID unavailable',
            ),
            SizedBox(height: 9),
            _InfoLine(label: 'Adapter', value: current.interfaceName),
            SizedBox(height: 9),
            _InfoLine(label: 'IP address', value: current.ipAddress),
            SizedBox(height: 9),
            _InfoLine(label: 'Subnet', value: current.cidr),
            SizedBox(height: 9),
            _InfoLine(label: 'Netmask', value: current.netmask),
            SizedBox(height: 9),
            _InfoLine(
              label: 'MAC address',
              value: current.macAddress ?? 'Unavailable',
            ),
            SizedBox(height: 9),
            _InfoLine(label: 'Possible hosts', value: '${current.hostCount}'),
            SizedBox(height: 12),
            Text(
              current.scanEligible
                  ? 'Eligible for bounded discovery scan'
                  : 'Network is unavailable or exceeds scan limit',
              style: TextStyle(
                fontSize: 11,
                color: current.scanEligible
                    ? Theme.of(context).colorScheme.primary
                    : Colors.orangeAccent,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ignore: unused_element
class _InterfaceDetails extends StatelessWidget {
  final LocalNetworkCandidate candidate;

  const _InterfaceDetails({required this.candidate});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Selected Network Interface',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurface,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          SizedBox(height: 13),
          _InfoLine(
            label: 'Wi-Fi name',
            value: candidate.ssid?.trim().isNotEmpty == true
                ? candidate.ssid!.trim()
                : 'SSID unavailable',
          ),
          SizedBox(height: 9),
          _InfoLine(label: 'Adapter', value: candidate.interfaceName),
          SizedBox(height: 9),
          _InfoLine(label: 'IP address', value: candidate.ipAddress),
          SizedBox(height: 9),
          _InfoLine(label: 'Subnet', value: candidate.cidr),
          SizedBox(height: 9),
          _InfoLine(
            label: 'MAC address',
            value: candidate.macAddress ?? 'Unavailable',
          ),
        ],
      ),
    );
  }
}

// ignore: unused_element
class _ScanSummary extends StatelessWidget {
  final DiscoveryScanResult result;

  const _ScanSummary({required this.result});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(17),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Last Scan Results',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurface,
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
          SizedBox(height: 6),
          Text(
            '${result.cidr} Ã¢â‚¬Â¢ ${result.elapsedSeconds}s',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 11,
            ),
          ),
          SizedBox(height: 15),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              _ResultMetric(label: 'Probed', value: '${result.targetsScanned}'),
              _ResultMetric(
                label: 'ICMP responses',
                value: '${result.icmpResponses}',
              ),
              _ResultMetric(
                label: 'New records',
                value: '${result.newDevices}',
              ),
              _ResultMetric(
                label: 'Updated',
                value: '${result.updatedDevices}',
              ),
              _ResultMetric(label: 'Review', value: '${result.reviewRequired}'),
            ],
          ),
        ],
      ),
    );
  }
}

class _ResultMetric extends StatelessWidget {
  final String label;
  final String value;

  const _ResultMetric({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 105,
      padding: EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(11),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: TextStyle(
              color: Theme.of(context).colorScheme.primary,
              fontWeight: FontWeight.w800,
              fontSize: 22,
            ),
          ),
          SizedBox(height: 5),
          Text(
            label,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 10,
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyInventory extends StatelessWidget {
  const _EmptyInventory();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(25),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: Column(
        children: [
          Icon(
            Icons.radar_rounded,
            size: 36,
            color: Theme.of(context).colorScheme.primary,
          ),
          SizedBox(height: 12),
          Text(
            'No devices recorded for this network',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurface,
              fontWeight: FontWeight.w700,
            ),
          ),
          SizedBox(height: 6),
          Text(
            'Use “Add device by IP” to check and register one device. No subnet discovery is run.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusPanel extends StatelessWidget {
  final String title;
  final String message;
  final VoidCallback onRetry;

  const _StatusPanel({
    required this.title,
    required this.message,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurface,
              fontWeight: FontWeight.w700,
            ),
          ),
          SizedBox(height: 8),
          Text(
            message,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 12,
            ),
          ),
          SizedBox(height: 12),
          TextButton.icon(
            onPressed: onRetry,
            icon: Icon(Icons.refresh_rounded),
            label: Text('Retry'),
          ),
        ],
      ),
    );
  }
}

class _DeviceCard extends StatelessWidget {
  final DeviceRecord device;
  final bool historical;
  final bool canManage;
  final VoidCallback? onTrustChanged;

  const _DeviceCard({required this.device, this.historical = false, this.canManage = false, this.onTrustChanged});

  Color _statusColor(BuildContext context) {
    switch (device.status.toLowerCase()) {
      case 'active':
        return Colors.greenAccent;
      case 'new':
        return Theme.of(context).colorScheme.primary;
      case 'cached':
        return Colors.orangeAccent;
      default:
        return Theme.of(context).colorScheme.onSurfaceVariant;
    }
  }

  @override
  Widget build(BuildContext context) {
    final primaryInterface = device.interfaces.isEmpty
        ? null
        : device.interfaces.firstWhere(
            (item) => item.isPrimary,
            orElse: () => device.interfaces.first,
          );

    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.devices_rounded,
                color: Theme.of(context).colorScheme.primary,
                size: 22,
              ),
              SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      device.hostname ?? 'Device ',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurface,
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'ID: ${device.id.substring(0, 8)} | ${device.deviceType}',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                decoration: BoxDecoration(
                  color: _statusColor(context).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  historical
                      ? 'LAST SEEN ${device.status.toUpperCase()}'
                      : device.status.toUpperCase(),
                  style: TextStyle(
                    fontSize: 9,
                    color: _statusColor(context),
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: 15),
          _InfoLine(
            label: 'IP address',
            value: primaryInterface?.ipAddress ?? 'Unavailable',
          ),
          SizedBox(height: 8),
          _InfoLine(
            label: 'MAC address',
            value: primaryInterface?.macAddress ?? 'Unavailable',
          ),
          SizedBox(height: 8),
          _InfoLine(label: 'Trust', value: device.trustState),
          SizedBox(height: 8),
          _InfoLine(
            label: 'Last seen',
            value: device.lastSeenAt?.toLocal().toString() ?? 'Unknown',
          ),
          if (canManage) ...[
            SizedBox(height: 10),
            Align(
              alignment: Alignment.centerRight,
              child: OutlinedButton.icon(
                onPressed: onTrustChanged,
                icon: Icon(device.trustState == 'trusted' ? Icons.verified_user_rounded : Icons.gpp_maybe_rounded),
                label: Text(device.trustState == 'trusted' ? 'Trusted · revoke' : 'Trust device'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _InfoLine extends StatelessWidget {
  final String label;
  final String value;

  const _InfoLine({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 100,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: TextStyle(
              fontSize: 11,
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
        ),
      ],
    );
  }
}
