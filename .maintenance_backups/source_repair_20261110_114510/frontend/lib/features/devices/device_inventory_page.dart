import 'package:flutter/material.dart';

import '../../app/app_theme.dart';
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
  List<LocalNetworkCandidate> _localNetworks = [];
  List<DeviceRecord> _devices = [];

  String? _selectedInterface;
  String _statusFilter = 'all';

  bool _loading = true;
  bool _scanning = false;
  String? _error;

  DiscoveryScanResult? _lastScan;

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

  LocalNetworkCandidate? get _selectedNetwork {
    for (final network in _localNetworks) {
      if (network.interfaceName == _selectedInterface) {
        return network;
      }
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
      final localNetworks = await _api.listLocalNetworks();

      var selected = _selectedInterface;

      final selectionExists = localNetworks.any(
        (item) => item.interfaceName == selected,
      );

      if (!selectionExists) {
        selected = localNetworks
            .where((item) => item.scanEligible && item.isUp)
            .map((item) => item.interfaceName)
            .firstOrNull;
      }

      final candidate = localNetworks
          .where((item) => item.interfaceName == selected)
          .firstOrNull;

      final matchingNetwork = candidate == null
          ? null
          : networks.where((item) => item.cidr == candidate.cidr).firstOrNull;

      final devices = matchingNetwork == null
          ? <DeviceRecord>[]
          : await _api.listDevices(networkId: matchingNetwork.id);

      if (!mounted) return;

      setState(() {
        _networks = networks;
        _localNetworks = localNetworks;
        _selectedInterface = selected;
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
      final statusMatches =
          _statusFilter == 'all' ||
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

  Future<void> _startScan() async {
    final candidate = _selectedNetwork;

    if (candidate == null || !candidate.scanEligible) {
      _showMessage('Select an eligible network interface.');
      return;
    }

    setState(() {
      _scanning = true;
      _error = null;
      _lastScan = null;
    });

    try {
      final result = await _api.scanNetwork(
        interfaceName: candidate.interfaceName,
      );

      if (!mounted) return;

      setState(() => _lastScan = result);

      await _loadData();

      if (mounted) {
        _showMessage(
          'Scan completed: ${result.newDevices} new records, '
          '${result.updatedDevices} updated.',
        );
      }
    } catch (error) {
      if (mounted) {
        setState(() => _error = error.toString());
      }
    } finally {
      if (mounted) {
        setState(() => _scanning = false);
      }
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final candidate = _selectedNetwork;
    final devices = _filteredDevices;

    return PageFrame(
      title: 'Network Discovery',
      subtitle:
          'Automatically discover and monitor your local network. ${_networks.length} saved networks.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _NetworkSelector(
            networks: _localNetworks,
            selectedInterface: _selectedInterface,
            onChanged: (value) {
              setState(() {
                _selectedInterface = value;
                _lastScan = null;
              });
              _loadData();
            },
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              OutlinedButton.icon(
                onPressed: _loading || _scanning ? null : _loadData,
                icon: const Icon(Icons.refresh_rounded, size: 17),
                label: const Text('Detect Networks'),
              ),
              FilledButton.icon(
                onPressed:
                    _scanning ||
                        _loading ||
                        candidate == null ||
                        !candidate.scanEligible
                    ? null
                    : _startScan,
                icon: _scanning
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.radar_rounded, size: 18),
                label: Text(
                  _scanning ? 'Scanning network...' : 'Scan Selected Network',
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          if (_error != null)
            _StatusPanel(
              title: 'Connection or discovery error',
              message: _error!,
              onRetry: _loadData,
            ),
          if (candidate != null) ...[
            _InterfaceDetails(candidate: candidate),
            const SizedBox(height: 20),
          ],
          if (_scanning) const LinearProgressIndicator(),
          if (_lastScan != null) _ScanSummary(result: _lastScan!),
          const SizedBox(height: 20),
          const Text(
            'Discovered Devices',
            style: TextStyle(
              color: TwinGuardTheme.textPrimary,
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 12),
          if (!_loading && _error == null)
            DropdownButtonFormField<String>(
              initialValue: _statusFilter,
              decoration: const InputDecoration(
                labelText: 'Filter by lifecycle status',
                filled: true,
              ),
              items: const [
                DropdownMenuItem(value: 'all', child: Text('All statuses')),
                DropdownMenuItem(value: 'new', child: Text('New')),
                DropdownMenuItem(value: 'active', child: Text('Active')),
                DropdownMenuItem(value: 'cached', child: Text('Cached')),
                DropdownMenuItem(value: 'unknown', child: Text('Unknown')),
              ],
              onChanged: (value) {
                if (value != null) {
                  setState(() => _statusFilter = value);
                }
              },
            ),
          const SizedBox(height: 12),
          if (_loading)
            const Center(
              child: Padding(
                padding: EdgeInsets.all(30),
                child: CircularProgressIndicator(),
              ),
            )
          else if (_error != null)
            const SizedBox.shrink()
          else if (devices.isEmpty)
            const _EmptyInventory()
          else ...[
            TextField(
              controller: _searchController,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search_rounded),
                hintText: 'Search hostname, IP, MAC or vendor',
                filled: true,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              '${devices.length} devices in selected network',
              style: const TextStyle(
                color: TwinGuardTheme.textSecondary,
                fontSize: 12,
              ),
            ),
            const SizedBox(height: 12),
            ...devices.map(
              (device) => Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _DeviceCard(device: device),
              ),
            ),
          ],
          const SizedBox(height: 20),
          const Text(
            'Discovery method: ICMP with ARP enrichment. '
            'Devices that block ICMP may not appear. '
            'AI analysis is not yet enabled.',
            style: TextStyle(
              color: TwinGuardTheme.textSecondary,
              fontSize: 11,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }
}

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
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: TwinGuardTheme.panel,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: TwinGuardTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              const Icon(
                Icons.wifi_find_rounded,
                color: TwinGuardTheme.accent,
                size: 25,
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Text(
                  'Detected Network Interfaces',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: TwinGuardTheme.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 15),
          if (networks.isEmpty)
            const Text(
              'No eligible local IPv4 interfaces detected.',
              style: TextStyle(
                color: TwinGuardTheme.textSecondary,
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
              decoration: const InputDecoration(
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
            const SizedBox(height: 16),
            _InfoLine(
              label: 'Wi-Fi name',
              value: current.ssid?.trim().isNotEmpty == true
                  ? current.ssid!.trim()
                  : 'SSID unavailable',
            ),
            const SizedBox(height: 9),
            _InfoLine(label: 'Adapter', value: current.interfaceName),
            const SizedBox(height: 9),
            _InfoLine(label: 'IP address', value: current.ipAddress),
            const SizedBox(height: 9),
            _InfoLine(label: 'Subnet', value: current.cidr),
            const SizedBox(height: 9),
            _InfoLine(label: 'Netmask', value: current.netmask),
            const SizedBox(height: 9),
            _InfoLine(
              label: 'MAC address',
              value: current.macAddress ?? 'Unavailable',
            ),
            const SizedBox(height: 9),
            _InfoLine(label: 'Possible hosts', value: '${current.hostCount}'),
            const SizedBox(height: 12),
            Text(
              current.scanEligible
                  ? 'Eligible for bounded discovery scan'
                  : 'Network is unavailable or exceeds scan limit',
              style: TextStyle(
                fontSize: 11,
                color: current.scanEligible
                    ? TwinGuardTheme.accent
                    : Colors.orangeAccent,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _InterfaceDetails extends StatelessWidget {
  final LocalNetworkCandidate candidate;

  const _InterfaceDetails({required this.candidate});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: TwinGuardTheme.panel,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: TwinGuardTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Selected Network Interface',
            style: TextStyle(
              color: TwinGuardTheme.textPrimary,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 13),
          _InfoLine(
            label: 'Wi-Fi name',
            value: candidate.ssid?.trim().isNotEmpty == true
                ? candidate.ssid!.trim()
                : 'SSID unavailable',
          ),
          const SizedBox(height: 9),
          _InfoLine(label: 'Adapter', value: candidate.interfaceName),
          const SizedBox(height: 9),
          _InfoLine(label: 'IP address', value: candidate.ipAddress),
          const SizedBox(height: 9),
          _InfoLine(label: 'Subnet', value: candidate.cidr),
          const SizedBox(height: 9),
          _InfoLine(
            label: 'MAC address',
            value: candidate.macAddress ?? 'Unavailable',
          ),
        ],
      ),
    );
  }
}

class _ScanSummary extends StatelessWidget {
  final DiscoveryScanResult result;

  const _ScanSummary({required this.result});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(17),
      decoration: BoxDecoration(
        color: TwinGuardTheme.panel,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: TwinGuardTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Last Scan Results',
            style: TextStyle(
              color: TwinGuardTheme.textPrimary,
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '${result.cidr} ÃƒÆ’Ã†â€™Ãƒâ€šÃ‚Â¢ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã…Â¡Ãƒâ€šÃ‚Â¬ÃƒÆ’Ã¢â‚¬Å¡Ãƒâ€šÃ‚Â¢ ${result.elapsedSeconds}s',
            style: const TextStyle(
              color: TwinGuardTheme.textSecondary,
              fontSize: 11,
            ),
          ),
          const SizedBox(height: 15),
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
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: TwinGuardTheme.panelLight,
        borderRadius: BorderRadius.circular(11),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: const TextStyle(
              color: TwinGuardTheme.accent,
              fontWeight: FontWeight.w800,
              fontSize: 22,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            label,
            style: const TextStyle(
              color: TwinGuardTheme.textSecondary,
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
      padding: const EdgeInsets.all(25),
      decoration: BoxDecoration(
        color: TwinGuardTheme.panel,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: TwinGuardTheme.border),
      ),
      child: const Column(
        children: [
          Icon(Icons.radar_rounded, size: 36, color: TwinGuardTheme.accent),
          SizedBox(height: 12),
          Text(
            'No devices recorded for this network',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: TwinGuardTheme.textPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
          SizedBox(height: 6),
          Text(
            'Select an eligible interface and scan to discover devices.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: TwinGuardTheme.textSecondary),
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
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: TwinGuardTheme.panel,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: TwinGuardTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              color: TwinGuardTheme.textPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            message,
            style: const TextStyle(
              color: TwinGuardTheme.textSecondary,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 12),
          TextButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Retry'),
          ),
        ],
      ),
    );
  }
}

class _DeviceCard extends StatelessWidget {
  final DeviceRecord device;

  const _DeviceCard({required this.device});

  Color get _statusColor {
    switch (device.status.toLowerCase()) {
      case 'active':
        return Colors.greenAccent;
      case 'new':
        return TwinGuardTheme.accent;
      case 'cached':
        return Colors.orangeAccent;
      default:
        return TwinGuardTheme.textSecondary;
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
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: TwinGuardTheme.panel,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: TwinGuardTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.devices_rounded,
                color: TwinGuardTheme.accent,
                size: 22,
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      device.hostname ?? 'Device ',
                      style: const TextStyle(
                        color: TwinGuardTheme.textPrimary,
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'ID: ${device.id.substring(0, 8)} | ${device.deviceType}',
                      style: const TextStyle(
                        color: TwinGuardTheme.textSecondary,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                decoration: BoxDecoration(
                  color: _statusColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  device.status.toUpperCase(),
                  style: TextStyle(
                    fontSize: 9,
                    color: _statusColor,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 15),
          _InfoLine(
            label: 'IP address',
            value: primaryInterface?.ipAddress ?? 'Unavailable',
          ),
          const SizedBox(height: 8),
          _InfoLine(
            label: 'MAC address',
            value: primaryInterface?.macAddress ?? 'Unavailable',
          ),
          const SizedBox(height: 8),
          _InfoLine(label: 'Trust', value: device.trustState),
          const SizedBox(height: 8),
          _InfoLine(
            label: 'Last seen',
            value: device.lastSeenAt?.toLocal().toString() ?? 'Unknown',
          ),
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
            style: const TextStyle(
              fontSize: 11,
              color: TwinGuardTheme.textSecondary,
            ),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(
              fontSize: 11,
              color: TwinGuardTheme.textPrimary,
            ),
          ),
        ),
      ],
    );
  }
}

class _InterfaceDetails extends StatelessWidget {
  final LocalNetworkCandidate candidate;

  const _InterfaceDetails({required this.candidate});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: TwinGuardTheme.panel,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: TwinGuardTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Selected Network Interface',
            style: TextStyle(
              color: TwinGuardTheme.textPrimary,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 13),
          _InfoLine(label: 'Interface', value: candidate.interfaceName),
          const SizedBox(height: 9),
          _InfoLine(label: 'IP address', value: candidate.ipAddress),
          const SizedBox(height: 9),
          _InfoLine(label: 'Subnet', value: candidate.cidr),
          const SizedBox(height: 9),
          _InfoLine(
            label: 'MAC address',
            value: candidate.macAddress ?? 'Unavailable',
          ),
        ],
      ),
    );
  }
}
