import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../../services/device_api.dart';
import '../../services/auth_session.dart';
import '../../widgets/page_frame.dart';

class NetworkMonitoringPage extends StatefulWidget {
  const NetworkMonitoringPage({super.key});

  @override
  State<NetworkMonitoringPage> createState() => _NetworkMonitoringPageState();
}

class _BandwidthSample {
  final DateTime time;
  final double download;
  final double upload;
  const _BandwidthSample(this.time, this.download, this.upload);
}

class _NetworkMonitoringPageState extends State<NetworkMonitoringPage> {
  final DeviceApiClient _api = DeviceApiClient();
  final http.Client _http = SessionHttpClient();
  List<LocalNetworkCandidate> _interfaces = [];
  List<NetworkRecord> _networks = [];
  final List<_BandwidthSample> _samples = [];
  Timer? _sampleTimer;
  bool _loading = true;
  bool _scanning = false;
  bool _sampleAvailable = false;
  String? _error;
  String? _scanMessage;
  String? _scanningInterface;
  String? _activeInterface;
  String? _activeIp;
  String? _activeCidr;
  String? _measurementNote;
  double _download = 0;
  double _upload = 0;

  @override
  void initState() {
    super.initState();
    _loadInventory();
    _sampleBandwidth();
    _sampleTimer = Timer.periodic(
      const Duration(seconds: 2),
      (_) => _sampleBandwidth(),
    );
  }

  @override
  void dispose() {
    _sampleTimer?.cancel();
    _api.close();
    _http.close();
    super.dispose();
  }

  Future<void> _loadInventory() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final results = await Future.wait([
        _api.listLocalNetworks(),
        _api.listNetworks(),
      ]);
      if (!mounted) return;
      setState(() {
        _interfaces = results[0] as List<LocalNetworkCandidate>;
        _networks = results[1] as List<NetworkRecord>;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _loading = false;
      });
    }
  }

  Future<void> _sampleBandwidth() async {
    try {
      final response = await _http
          .get(Uri.parse('$apiBaseUrl/monitoring/bandwidth'))
          .timeout(const Duration(seconds: 8));
      final decoded = jsonDecode(response.body);
      if (response.statusCode < 200 ||
          response.statusCode >= 300 ||
          decoded is! Map<String, dynamic>) {
        throw Exception(
          decoded is Map
              ? decoded['detail'] ?? 'Bandwidth sample failed'
              : 'Bandwidth sample failed',
        );
      }
      if (!mounted) return;
      if (decoded['available'] != true) {
        setState(() {
          _sampleAvailable = false;
          _measurementNote = decoded['message']?.toString();
        });
        return;
      }
      final download = (decoded['download_mbps'] as num?)?.toDouble() ?? 0;
      final upload = (decoded['upload_mbps'] as num?)?.toDouble() ?? 0;
      final ready = decoded['sample_ready'] == true;
      final history = decoded['history'] as List<dynamic>? ?? [];
      setState(() {
        _sampleAvailable = true;
        _activeInterface = decoded['interface_name']?.toString();
        _activeIp = decoded['local_ip']?.toString();
        _activeCidr = decoded['cidr']?.toString();
        _measurementNote = decoded['note']?.toString();
        _download = ready ? download : 0;
        _upload = ready ? upload : 0;
        if (history.isNotEmpty) {
          _samples
            ..clear()
            ..addAll(
              history.whereType<Map>().map(
                (raw) => _BandwidthSample(
                  DateTime.tryParse(raw['sampled_at']?.toString() ?? '') ??
                      DateTime.now(),
                  (raw['download_mbps'] as num?)?.toDouble() ?? 0,
                  (raw['upload_mbps'] as num?)?.toDouble() ?? 0,
                ),
              ),
            );
        }
        if (ready) {
          final sampleTime =
              DateTime.tryParse(decoded['sampled_at']?.toString() ?? '') ??
              DateTime.now();
          if (_samples.isEmpty || sampleTime.isAfter(_samples.last.time)) {
            _samples.add(_BandwidthSample(sampleTime, download, upload));
          }
          if (_samples.length > 150) _samples.removeAt(0);
        }
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _sampleAvailable = false;
        _measurementNote = 'Bandwidth sampling unavailable: $error';
      });
    }
  }

  Future<void> _scan(LocalNetworkCandidate candidate) async {
    setState(() {
      _scanning = true;
      _scanningInterface = candidate.interfaceName;
      _scanMessage = null;
      _error = null;
    });
    try {
      final result = await _api.scanNetwork(
        interfaceName: candidate.interfaceName,
      );
      if (!mounted) return;
      setState(() {
        _scanMessage =
            'Scan completed on ${result.interfaceName} (${result.cidr}). ${result.icmpResponses} responsive hosts; ${result.newDevices} new devices; ${result.updatedDevices} updated.';
        _scanning = false;
        _scanningInterface = null;
      });
      await _loadInventory();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _scanning = false;
        _scanningInterface = null;
      });
    }
  }

  double get _peakDownload => _samples.fold<double>(
    0,
    (value, item) => math.max(value, item.download).toDouble(),
  );
  double get _peakUpload => _samples.fold<double>(
    0,
    (value, item) => math.max(value, item.upload).toDouble(),
  );
  double get _averageDownload => _samples.isEmpty
      ? 0
      : _samples.fold<double>(0, (sum, item) => sum + item.download) /
            _samples.length;
  double get _averageUpload => _samples.isEmpty
      ? 0
      : _samples.fold<double>(0, (sum, item) => sum + item.upload) /
            _samples.length;

  @override
  Widget build(BuildContext context) => PageFrame(
    title: 'Network Monitoring',
    subtitle: 'Live throughput, local network health and device discovery.',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _bandwidthPanel(),
        const SizedBox(height: 22),
        Row(
          children: [
            Expanded(
              child: Text(
                'Connected network interfaces',
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
              ),
            ),
            IconButton(
              onPressed: _loading ? null : _loadInventory,
              icon: const Icon(Icons.refresh_rounded),
            ),
          ],
        ),
        if (_loading) const LinearProgressIndicator(),
        if (_error != null) _notice(_error!, warning: true),
        if (_scanMessage != null) _notice(_scanMessage!),
        if (!_loading && _interfaces.isEmpty)
          _notice(
            'No eligible physical LAN interfaces were detected. Check that the computer is connected to a private Wi-Fi or Ethernet network.',
          ),
        ..._interfaces.map(_interfaceCard),
        const SizedBox(height: 20),
        Text(
          'Known discovered networks',
          style: Theme.of(
            context,
          ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 10),
        if (_networks.isEmpty && !_loading)
          _notice(
            'No network records are stored yet. Run a discovery scan from an eligible interface.',
          ),
        ..._networks.map((network) => _networkCard(network)),
      ],
    ),
  );

  Widget _bandwidthPanel() {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainer,
        border: Border.all(color: theme.colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.swap_vert_rounded),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Internet bandwidth',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(
                  color: _sampleAvailable
                      ? const Color(0x1F42B883)
                      : theme.colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  _sampleAvailable ? 'LIVE · 2s' : 'WAITING',
                  style: TextStyle(
                    color: _sampleAvailable
                        ? const Color(0xFF42B883)
                        : theme.colorScheme.onSurfaceVariant,
                    fontSize: 9,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            _activeInterface == null
                ? 'Waiting for an active physical interface'
                : '$_activeInterface · ${_activeIp ?? 'IP unavailable'} · ${_activeCidr ?? ''}',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _speedMetric(
                  'Download',
                  _download,
                  Icons.south_rounded,
                  const Color(0xFF36B985),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _speedMetric(
                  'Upload',
                  _upload,
                  Icons.north_rounded,
                  const Color(0xFF5798E8),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Persisted throughput history · recent 12 minutes',
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Text(
                '${_samples.length} samples',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 190,
            width: double.infinity,
            child: _samples.length < 2
                ? Center(
                    child: Text(
                      'Collecting measurements…',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  )
                : CustomPaint(
                    painter: _BandwidthChartPainter(
                      samples: List<_BandwidthSample>.of(_samples),
                      gridColor: theme.colorScheme.outlineVariant,
                      downloadColor: const Color(0xFF36B985),
                      uploadColor: const Color(0xFF5798E8),
                    ),
                  ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 16,
            runSpacing: 8,
            children: [
              _legend(const Color(0xFF36B985), 'Download'),
              _legend(const Color(0xFF5798E8), 'Upload'),
              Text(
                'Peak ↓ ${_peakDownload.toStringAsFixed(2)} Mbps',
                style: theme.textTheme.labelSmall,
              ),
              Text(
                'Peak ↑ ${_peakUpload.toStringAsFixed(2)} Mbps',
                style: theme.textTheme.labelSmall,
              ),
              Text(
                'Avg ↓ ${_averageDownload.toStringAsFixed(2)} Mbps',
                style: theme.textTheme.labelSmall,
              ),
              Text(
                'Avg ↑ ${_averageUpload.toStringAsFixed(2)} Mbps',
                style: theme.textTheme.labelSmall,
              ),
            ],
          ),
          if (_measurementNote != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                _measurementNote!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  height: 1.4,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _speedMetric(String label, double value, IconData icon, Color color) =>
      Container(
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, color: color, size: 17),
                const SizedBox(width: 6),
                Text(label, style: Theme.of(context).textTheme.labelMedium),
              ],
            ),
            const SizedBox(height: 7),
            Text(
              value.toStringAsFixed(2),
              style: Theme.of(
                context,
              ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
            ),
            Text(
              'Mbps',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      );

  Widget _legend(Color color, String label) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 9,
        height: 9,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
      const SizedBox(width: 5),
      Text(label, style: Theme.of(context).textTheme.labelSmall),
    ],
  );

  Widget _interfaceCard(LocalNetworkCandidate item) => Container(
    margin: const EdgeInsets.only(bottom: 10),
    padding: const EdgeInsets.all(15),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainer,
      border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      borderRadius: BorderRadius.circular(13),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(
              Icons.lan_rounded,
              color: Theme.of(context).colorScheme.primary,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                item.interfaceName,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            Text(
              item.isUp ? 'UP' : 'DOWN',
              style: TextStyle(
                color: item.isUp
                    ? const Color(0xFF36B985)
                    : Theme.of(context).colorScheme.onSurfaceVariant,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          '${item.ipAddress}/${item.netmask} · ${item.cidr}',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        Text(
          'SSID: ${item.ssid ?? 'Not available'} · Hosts: ${item.hostCount}',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 10),
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton.icon(
            onPressed: !item.scanEligible || _scanning
                ? null
                : () => _scan(item),
            icon: _scanning && _scanningInterface == item.interfaceName
                ? const SizedBox(
                    width: 15,
                    height: 15,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.radar_rounded, size: 17),
            label: Text(
              _scanning && _scanningInterface == item.interfaceName
                  ? 'Scanning…'
                  : item.scanEligible
                  ? 'Scan network'
                  : 'Not eligible',
            ),
          ),
        ),
      ],
    ),
  );

  Widget _networkCard(NetworkRecord network) => Container(
    margin: const EdgeInsets.only(bottom: 9),
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainer,
      border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Row(
      children: [
        Icon(
          Icons.router_rounded,
          color: Theme.of(context).colorScheme.primary,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                network.name,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              Text(
                '${network.cidr ?? 'CIDR unavailable'} · Gateway ${network.gatewayIp ?? 'unknown'}',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _notice(String text, {bool warning = false}) => Container(
    width: double.infinity,
    margin: const EdgeInsets.only(top: 9),
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainer,
      border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      borderRadius: BorderRadius.circular(11),
    ),
    child: Text(
      text,
      style: TextStyle(
        color: warning
            ? Colors.orange
            : Theme.of(context).colorScheme.onSurfaceVariant,
        fontSize: 12,
        height: 1.5,
      ),
    ),
  );
}

class _BandwidthChartPainter extends CustomPainter {
  final List<_BandwidthSample> samples;
  final Color gridColor;
  final Color downloadColor;
  final Color uploadColor;
  const _BandwidthChartPainter({
    required this.samples,
    required this.gridColor,
    required this.downloadColor,
    required this.uploadColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const left = 42.0;
    const right = 8.0;
    const top = 8.0;
    const bottom = 22.0;
    final chart = Rect.fromLTRB(
      left,
      top,
      size.width - right,
      size.height - bottom,
    );
    final grid = Paint()
      ..color = gridColor
      ..strokeWidth = 0.7;
    final textStyle = TextStyle(color: gridColor, fontSize: 9);
    for (var i = 0; i <= 4; i++) {
      final y = chart.top + chart.height * i / 4;
      canvas.drawLine(Offset(chart.left, y), Offset(chart.right, y), grid);
    }
    final maximum = math
        .max(
          1.0,
          samples.fold<double>(
                0,
                (m, s) =>
                    math.max(m, math.max(s.download, s.upload)).toDouble(),
              ) *
              1.15,
        )
        .toDouble();
    for (var i = 0; i <= 4; i++) {
      final value = maximum * (4 - i) / 4;
      final tp = TextPainter(
        text: TextSpan(
          text: value.toStringAsFixed(value >= 10 ? 0 : 1),
          style: textStyle,
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: left - 5);
      tp.paint(canvas, Offset(0, chart.top + chart.height * i / 4 - 5));
    }
    _drawLine(
      canvas,
      chart,
      samples.map((s) => s.download).toList(),
      maximum,
      downloadColor,
    );
    _drawLine(
      canvas,
      chart,
      samples.map((s) => s.upload).toList(),
      maximum,
      uploadColor,
    );
    final start = TextPainter(
      text: TextSpan(text: 'oldest', style: textStyle),
      textDirection: TextDirection.ltr,
    )..layout();
    final end = TextPainter(
      text: TextSpan(text: 'now', style: textStyle),
      textDirection: TextDirection.ltr,
    )..layout();
    start.paint(canvas, Offset(chart.left, chart.bottom + 6));
    end.paint(canvas, Offset(chart.right - end.width, chart.bottom + 6));
  }

  void _drawLine(
    Canvas canvas,
    Rect chart,
    List<double> values,
    double maximum,
    Color color,
  ) {
    if (values.length < 2) return;
    final path = Path();
    for (var i = 0; i < values.length; i++) {
      final x = chart.left + chart.width * i / (values.length - 1);
      final y =
          chart.bottom -
          (values[i] / maximum).clamp(0.0, 1.0).toDouble() * chart.height;
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(covariant _BandwidthChartPainter oldDelegate) =>
      oldDelegate.samples != samples || oldDelegate.gridColor != gridColor;
}
