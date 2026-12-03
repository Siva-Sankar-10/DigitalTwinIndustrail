import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../services/device_api.dart';
import '../../services/topology_api.dart';
import '../../widgets/page_frame.dart';

class TopologyPage extends StatefulWidget {
  const TopologyPage({super.key});

  @override
  State<TopologyPage> createState() => _TopologyPageState();
}

class _TopologyPageState extends State<TopologyPage> {
  final TopologyApiClient _api = TopologyApiClient();

  List<NetworkRecord> _networks = [];
  String? _selectedNetworkId;
  NetworkTopology? _topology;

  bool _loading = true;
  bool _refreshing = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadInitialData();
  }

  @override
  void dispose() {
    _api.close();
    super.dispose();
  }

  Future<void> _loadInitialData() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final results = await Future.wait([
        _api.listNetworks(),
        _api.listLocalNetworks(),
      ]);

      final networks = results[0] as List<NetworkRecord>;
      final candidates = results[1] as List<LocalNetworkCandidate>;

      String? selectedId;

      for (final candidate in candidates) {
        if (!candidate.scanEligible || !candidate.isUp) {
          continue;
        }

        for (final network in networks) {
          if (network.cidr == candidate.cidr) {
            selectedId = network.id;
            break;
          }
        }

        if (selectedId != null) {
          break;
        }
      }

      selectedId ??= networks.isNotEmpty ? networks.first.id : null;

      NetworkTopology? topology;

      if (selectedId != null) {
        topology = await _api.getTopology(selectedId);
      }

      if (!mounted) return;

      setState(() {
        _networks = networks;
        _selectedNetworkId = selectedId;
        _topology = topology;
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

  Future<void> _refreshTopology() async {
    final networkId = _selectedNetworkId;

    if (networkId == null) {
      await _loadInitialData();
      return;
    }

    setState(() {
      _refreshing = true;
      _error = null;
    });

    try {
      final topology = await _api.getTopology(networkId);

      if (!mounted) return;

      setState(() {
        _topology = topology;
        _refreshing = false;
      });
    } catch (error) {
      if (!mounted) return;

      setState(() {
        _error = error.toString();
        _refreshing = false;
      });
    }
  }

  Future<void> _selectNetwork(String? networkId) async {
    if (networkId == null) return;

    setState(() {
      _selectedNetworkId = networkId;
      _loading = true;
      _error = null;
      _topology = null;
    });

    try {
      final topology = await _api.getTopology(networkId);

      if (!mounted) return;

      setState(() {
        _topology = topology;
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

  @override
  Widget build(BuildContext context) {
    return PageFrame(
      title: 'Network Topology',
      subtitle:
          'Visualize discovered devices and logical network relationships.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildNetworkSelector(),
          SizedBox(height: 18),
          if (_loading)
            Center(
              child: Padding(
                padding: EdgeInsets.all(50),
                child: CircularProgressIndicator(
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
            )
          else if (_error != null)
            _buildError()
          else if (_topology == null)
            _buildEmpty()
          else
            _buildTopologyContent(),
        ],
      ),
    );
  }

  Widget _buildNetworkSelector() {
    return Container(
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
            'SELECT NETWORK',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 10,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.2,
            ),
          ),
          SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: _selectedNetworkId,
                  isExpanded: true,
                  dropdownColor: Theme.of(context).colorScheme.surfaceContainer,
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: Theme.of(
                      context,
                    ).colorScheme.surfaceContainerHighest,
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
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                  ),
                  hint: Text('Choose a network'),
                  items: _networks.map((network) {
                    return DropdownMenuItem<String>(
                      value: network.id,
                      child: Text(
                        '${network.name} (${network.cidr ?? "No CIDR"})',
                        overflow: TextOverflow.ellipsis,
                      ),
                    );
                  }).toList(),
                  onChanged: _selectNetwork,
                ),
              ),
              SizedBox(width: 10),
              IconButton.filled(
                onPressed: _loading || _refreshing ? null : _refreshTopology,
                icon: _refreshing
                    ? SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Icon(Icons.refresh_rounded),
                tooltip: 'Refresh topology',
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTopologyContent() {
    final topology = _topology!;

    // Include active, cached, offline, and unverified nodes so the topology
    // remains useful as a last-known inventory.
    final allDevices = topology.nodes.where((node) => node.type != 'network').toList();
    final visibleNodes = topology.nodes;

    final visibleNodeIds = visibleNodes.map((node) => node.id).toSet();

    final visibleEdges = topology.edges
        .where(
          (edge) =>
              visibleNodeIds.contains(edge.source) &&
              visibleNodeIds.contains(edge.target),
        )
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSummary(allDevices.length, visibleEdges.length),
        SizedBox(height: 18),
        _buildGraph(visibleNodes, visibleEdges, topology.cidr),
        SizedBox(height: 22),
        _buildDeviceList(allDevices),
        if (topology.truncated) ...[
          SizedBox(height: 12),
          Text(
            'Some devices are not displayed because the API result was truncated.',
            style: TextStyle(color: Colors.orangeAccent, fontSize: 12),
          ),
        ],
      ],
    );
  }

  Widget _buildSummary(int activeDeviceCount, int relationshipCount) {
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        _metricCard(
          'ACTIVE DEVICES',
          activeDeviceCount.toString(),
          Icons.check_circle_outline_rounded,
        ),
        _metricCard(
          'ACTIVE RELATIONSHIPS',
          relationshipCount.toString(),
          Icons.hub_rounded,
        ),
      ],
    );
  }

  Widget _metricCard(String label, String value, IconData icon) {
    return Container(
      width: 145,
      padding: EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 19, color: Theme.of(context).colorScheme.primary),
          SizedBox(height: 10),
          Text(
            value,
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
          SizedBox(height: 3),
          Text(
            label,
            style: TextStyle(
              fontSize: 9,
              letterSpacing: 1,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGraph(
    List<TopologyNode> nodes,
    List<TopologyEdge> edges,
    String cidr,
  ) {
    final deviceCount = nodes.where((node) => node.type != 'network').length;

    // Five columns keep the graph reasonably wide on a phone/tablet.
    // Additional devices are placed on new rows, so 100 devices do not
    // create an extremely wide canvas.
    const graphWidth = 1200.0;
    const columns = 5;
    const rowSpacing = 125.0;
    final rows = (deviceCount / columns).ceil();
    final graphHeight = math.max(440.0, 260.0 + rows * rowSpacing);

    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.all(16),
            child: Row(
              children: [
                Icon(
                  Icons.hub_rounded,
                  color: Theme.of(context).colorScheme.primary,
                  size: 19,
                ),
                SizedBox(width: 9),
                Expanded(
                  child: Text(
                    'NETWORK MAP',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurface,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1,
                    ),
                  ),
                ),
                Text(
                  cidr,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
          Divider(
            height: 1,
            color: Theme.of(context).colorScheme.outlineVariant,
          ),
          SizedBox(
            height: graphHeight,
            child: ClipRect(
              child: InteractiveViewer(
                constrained: false,
                minScale: 0.45,
                maxScale: 2.5,
                boundaryMargin: EdgeInsets.all(120),
                child: SizedBox(
                  width: graphWidth,
                  height: graphHeight,
                  child: CustomPaint(
                    painter: _TopologyPainter(
                      nodes: nodes,
                      edges: edges,
                      canvasWidth: graphWidth,
                      canvasHeight: graphHeight,
                      surfaceFill: Theme.of(
                        context,
                      ).colorScheme.surfaceContainerHighest,
                      titleColor: Theme.of(context).colorScheme.onSurface,
                      mutedColor: Theme.of(
                        context,
                      ).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ),
          ),
          Divider(
            height: 1,
            color: Theme.of(context).colorScheme.outlineVariant,
          ),
          Padding(
            padding: EdgeInsets.all(13),
            child: Wrap(
              spacing: 16,
              runSpacing: 9,
              children: [
                _LegendItem(color: Color(0xFF36D6B0), label: 'Network'),
                _LegendItem(color: Color(0xFF4DA3FF), label: 'Active device'),
                _LegendItem(color: Color(0xFFFFB454), label: 'New device'),
                _LegendItem(color: Color(0xFF9AA9BD), label: 'Other / unknown'),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDeviceList(List<TopologyNode> devices) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'ACTIVE DEVICES',
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurface,
            fontWeight: FontWeight.w800,
            fontSize: 12,
            letterSpacing: 1,
          ),
        ),
        SizedBox(height: 12),
        if (devices.isEmpty) _buildEmpty() else ...devices.map(_deviceCard),
      ],
    );
  }

  Widget _deviceCard(TopologyNode node) {
    final color = _statusColor(node.status);

    return Container(
      margin: EdgeInsets.only(bottom: 10),
      padding: EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(_nodeIcon(node), color: color, size: 21),
          ),
          SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  node.label,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurface,
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
                SizedBox(height: 5),
                Text(
                  'IP: ${node.ipAddress ?? "Not available"}',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    fontSize: 11,
                  ),
                ),
                SizedBox(height: 3),
                Text(
                  'MAC: ${node.macAddress ?? "Not available"}',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    fontSize: 11,
                  ),
                ),
                if (node.vendor != null) ...[
                  SizedBox(height: 3),
                  Text(
                    'Vendor: ${node.vendor}',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                      fontSize: 11,
                    ),
                  ),
                ],
                if (node.trustState != null) ...[
                  SizedBox(height: 3),
                  Text(
                    'Trust: ${node.trustState}',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                      fontSize: 11,
                    ),
                  ),
                ],
                if (node.interfaceCount != null || node.routeCount != null) ...[
                  SizedBox(height: 3),
                  Text('Interfaces ${node.interfaceCount ?? 0} · IPv4 routes ${node.routeCount ?? 0} · LLDP neighbors ${node.lldpNeighbors.length}', style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 11)),
                  if (node.lastPolledAt != null)
                    Text('SNMP read ${node.lastPolledAt!.toLocal()}', style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 10)),
                ],
              ],
            ),
          ),
          SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              _statusChip(node.status, color),
              SizedBox(height: 6),
              Text(
                node.role.replaceAll('_', ' '),
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  fontSize: 9,
                ),
                textAlign: TextAlign.end,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _statusChip(String status, Color color) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Text(
        status.toUpperCase(),
        style: TextStyle(
          color: color,
          fontSize: 9,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }

  Widget _buildError() {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.redAccent.withValues(alpha: 0.5)),
      ),
      child: Column(
        children: [
          Icon(Icons.error_outline_rounded, color: Colors.redAccent, size: 34),
          SizedBox(height: 10),
          Text(
            'Unable to load topology',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurface,
              fontWeight: FontWeight.w700,
            ),
          ),
          SizedBox(height: 7),
          Text(
            _error ?? 'Unknown error',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 12,
            ),
          ),
          SizedBox(height: 14),
          OutlinedButton.icon(
            onPressed: _loadInitialData,
            icon: Icon(Icons.refresh),
            label: Text('Try again'),
          ),
        ],
      ),
    );
  }

  Widget _buildEmpty() {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(25),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: Column(
        children: [
          Icon(
            Icons.device_hub_outlined,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            size: 38,
          ),
          SizedBox(height: 10),
          Text(
            'No topology data available',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurface,
              fontWeight: FontWeight.w700,
            ),
          ),
          SizedBox(height: 5),
          Text(
            'Select a network with discovered devices.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }
}

Color _statusColor(String status) {
  switch (status.toLowerCase()) {
    case 'active':
      return Color(0xFF4DA3FF);
    case 'new':
      return Color(0xFFFFB454);
    case 'cached':
      return Color(0xFFB69CFF);
    case 'available':
      return Color(0xFF36D6B0);
    default:
      return Color(0xFF9AA9BD);
  }
}

IconData _nodeIcon(TopologyNode node) {
  if (node.role == 'gateway') return Icons.router_rounded;
  if (node.role == 'monitoring_host') return Icons.laptop_rounded;
  if (node.type == 'network') return Icons.hub_rounded;
  return Icons.devices_other_rounded;
}

class _LegendItem extends StatelessWidget {
  final Color color;
  final String label;

  const _LegendItem({required this.color, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        SizedBox(width: 6),
        Text(
          label,
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            fontSize: 10,
          ),
        ),
      ],
    );
  }
}

class _TopologyPainter extends CustomPainter {
  final List<TopologyNode> nodes;
  final List<TopologyEdge> edges;

  _TopologyPainter({
    required this.nodes,
    required this.edges,
    required this.canvasWidth,
    required this.canvasHeight,
    required this.surfaceFill,
    required this.titleColor,
    required this.mutedColor,
  });

  final double canvasWidth;
  final double canvasHeight;
  final Color surfaceFill;
  final Color titleColor;
  final Color mutedColor;

  Map<String, Offset> _positions() {
    final positions = <String, Offset>{};

    final networkNodes = nodes.where((node) => node.type == 'network').toList();

    final otherNodes = nodes.where((node) => node.type != 'network').toList();

    final centerX = canvasWidth / 2;

    for (var i = 0; i < networkNodes.length; i++) {
      positions[networkNodes[i].id] = Offset(centerX, 75.0 + i * 105.0);
    }

    // Arrange devices in a five-column grid. This avoids the overlap that
    // occurs when many nodes are placed around a fixed-height ellipse.
    const columns = 5;
    const horizontalSpacing = 220.0;
    const verticalSpacing = 125.0;
    const firstDeviceY = 230.0;
    final totalGridWidth = (columns - 1) * horizontalSpacing;
    final firstDeviceX = (canvasWidth - totalGridWidth) / 2;

    for (var i = 0; i < otherNodes.length; i++) {
      final row = i ~/ columns;
      final column = i % columns;

      positions[otherNodes[i].id] = Offset(
        firstDeviceX + column * horizontalSpacing,
        firstDeviceY + row * verticalSpacing,
      );
    }

    return positions;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final positions = _positions();

    final edgePaint = Paint()
      ..color = Color(0xFF60748F).withValues(alpha: 0.7)
      ..strokeWidth = 1.8
      ..style = PaintingStyle.stroke;

    for (final edge in edges) {
      final start = positions[edge.source];
      final end = positions[edge.target];

      if (start == null || end == null) continue;

      canvas.drawLine(start, end, edgePaint);
    }

    for (final node in nodes) {
      final center = positions[node.id];

      if (center == null) continue;

      final isNetwork = node.type == 'network';
      final width = isNetwork ? 190.0 : 170.0;
      final height = isNetwork ? 76.0 : 72.0;

      final rect = Rect.fromCenter(
        center: center,
        width: width,
        height: height,
      );

      final color = _statusColor(node.status);

      final fillPaint = Paint()..color = surfaceFill;

      final borderPaint = Paint()
        ..color = color
        ..strokeWidth = 1.8
        ..style = PaintingStyle.stroke;

      final roundedRect = RRect.fromRectAndRadius(rect, Radius.circular(12));

      canvas.drawRRect(roundedRect, fillPaint);
      canvas.drawRRect(roundedRect, borderPaint);

      final title = TextPainter(
        text: TextSpan(
          text: node.label,
          style: TextStyle(
            color: titleColor,
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: width - 18);

      final ip = TextPainter(
        text: TextSpan(
          text: node.ipAddress ?? node.cidr ?? node.role,
          style: TextStyle(color: mutedColor, fontSize: 10),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: width - 18);

      final status = TextPainter(
        text: TextSpan(
          text: node.status.toUpperCase(),
          style: TextStyle(
            color: color,
            fontSize: 8,
            fontWeight: FontWeight.w800,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: width - 18);

      title.paint(canvas, Offset(center.dx - title.width / 2, rect.top + 10));

      ip.paint(canvas, Offset(center.dx - ip.width / 2, rect.top + 31));

      status.paint(canvas, Offset(center.dx - status.width / 2, rect.top + 51));
    }

    final note = TextPainter(
      text: TextSpan(
        text: 'Lines represent backend-reported relationships',
        style: TextStyle(color: mutedColor, fontSize: 10),
      ),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: canvasWidth - 30);

    note.paint(canvas, Offset(15, canvasHeight - 20));
  }

  @override
  bool shouldRepaint(covariant _TopologyPainter oldDelegate) {
    return oldDelegate.nodes != nodes ||
        oldDelegate.edges != edges ||
        oldDelegate.surfaceFill != surfaceFill ||
        oldDelegate.titleColor != titleColor ||
        oldDelegate.mutedColor != mutedColor;
  }
}
