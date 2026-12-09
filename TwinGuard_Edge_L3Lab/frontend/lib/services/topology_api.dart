import 'dart:convert';

import 'package:http/http.dart' as http;

import 'device_api.dart';
import 'auth_session.dart';

class TopologyNode {
  final String id;
  final String label;
  final String type;
  final String role;
  final String status;
  final String? trustState;
  final String? ipAddress;
  final String? macAddress;
  final String? vendor;
  final String? cidr;
  final int? interfaceCount;
  final int? routeCount;
  final List<dynamic> interfaces;
  final List<dynamic> routes;
  final List<dynamic> lldpNeighbors;
  final DateTime? lastPolledAt;

  const TopologyNode({
    required this.id,
    required this.label,
    required this.type,
    required this.role,
    required this.status,
    this.trustState,
    this.ipAddress,
    this.macAddress,
    this.vendor,
    this.cidr,
    this.interfaceCount,
    this.routeCount,
    this.interfaces = const [],
    this.routes = const [],
    this.lldpNeighbors = const [],
    this.lastPolledAt,
  });

  factory TopologyNode.fromJson(Map<String, dynamic> json) {
    return TopologyNode(
      id: json['id']?.toString() ?? '',
      label: json['label']?.toString() ?? 'Unknown device',
      type: json['type']?.toString() ?? 'unknown',
      role: json['role']?.toString() ?? 'device',
      status: json['status']?.toString() ?? 'unknown',
      trustState: json['trust_state']?.toString(),
      ipAddress: json['ip_address']?.toString(),
      macAddress: json['mac_address']?.toString(),
      vendor: json['vendor']?.toString(),
      cidr: json['cidr']?.toString(),
      interfaceCount: json['interface_count'] as int?,
      routeCount: json['route_count'] as int?,
      interfaces: json['interfaces'] as List<dynamic>? ?? const [],
      routes: json['ipv4_routes'] as List<dynamic>? ?? const [],
      lldpNeighbors: json['lldp_neighbors'] as List<dynamic>? ?? const [],
      lastPolledAt: json['last_polled_at'] == null ? null : DateTime.tryParse(json['last_polled_at'].toString()),
    );
  }
}

class TopologyEdge {
  final String source;
  final String target;
  final String relationship;
  final String evidence;

  const TopologyEdge({
    required this.source,
    required this.target,
    required this.relationship,
    required this.evidence,
  });

  factory TopologyEdge.fromJson(Map<String, dynamic> json) {
    return TopologyEdge(
      source: json['source']?.toString() ?? '',
      target: json['target']?.toString() ?? '',
      relationship: json['relationship']?.toString() ?? '',
      evidence: json['evidence']?.toString() ?? '',
    );
  }
}

class NetworkTopology {
  final String networkId;
  final String networkName;
  final String cidr;
  final String? gatewayIp;
  final List<TopologyNode> nodes;
  final List<TopologyEdge> edges;
  final int totalDevices;
  final bool truncated;

  const NetworkTopology({
    required this.networkId,
    required this.networkName,
    required this.cidr,
    this.gatewayIp,
    required this.nodes,
    required this.edges,
    required this.totalDevices,
    required this.truncated,
  });

  factory NetworkTopology.fromJson(Map<String, dynamic> json) {
    final rawNodes = json['nodes'] as List<dynamic>? ?? [];
    final rawEdges = json['edges'] as List<dynamic>? ?? [];

    return NetworkTopology(
      networkId: json['network_id']?.toString() ?? '',
      networkName: json['network_name']?.toString() ?? 'Network',
      cidr: json['cidr']?.toString() ?? '',
      gatewayIp: json['gateway_ip']?.toString(),
      nodes: rawNodes
          .map((item) => TopologyNode.fromJson(item as Map<String, dynamic>))
          .toList(),
      edges: rawEdges
          .map((item) => TopologyEdge.fromJson(item as Map<String, dynamic>))
          .toList(),
      totalDevices: json['total_devices'] as int? ?? 0,
      truncated: json['truncated'] as bool? ?? false,
    );
  }
}

class TopologyApiClient {
  final http.Client _client;

  TopologyApiClient({http.Client? client}) : _client = client ?? SessionHttpClient();

  Future<List<NetworkRecord>> listNetworks() async {
    final response = await _client
        .get(Uri.parse('$apiBaseUrl/networks'))
        .timeout(const Duration(seconds: 20));

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('Unable to load networks: ${response.statusCode}');
    }

    final data = jsonDecode(response.body) as List<dynamic>;

    return data
        .map((item) => NetworkRecord.fromJson(item as Map<String, dynamic>))
        .toList();
  }

  Future<List<LocalNetworkCandidate>> listLocalNetworks() async {
    final response = await _client
        .get(Uri.parse('$apiBaseUrl/discovery/local-networks'))
        .timeout(const Duration(seconds: 20));

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(
        'Unable to detect local networks: ${response.statusCode}',
      );
    }

    final data = jsonDecode(response.body) as List<dynamic>;

    return data
        .map(
          (item) =>
              LocalNetworkCandidate.fromJson(item as Map<String, dynamic>),
        )
        .toList();
  }

  Future<NetworkTopology> getTopology(String networkId) async {
    final response = await _client
        .get(Uri.parse('$apiBaseUrl/topology/$networkId'))
        .timeout(const Duration(seconds: 20));

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('Unable to load topology: ${response.statusCode}');
    }

    return NetworkTopology.fromJson(
      jsonDecode(response.body) as Map<String, dynamic>,
    );
  }

  void close() {
    _client.close();
  }
}
