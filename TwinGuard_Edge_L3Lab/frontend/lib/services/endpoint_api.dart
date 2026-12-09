import 'dart:convert';

import 'package:http/http.dart' as http;

import 'device_api.dart' show apiBaseUrl;
import 'auth_session.dart';

class EndpointAgentRecord {
  final String id;
  final String hostname;
  final String operatingSystem;
  final String osRelease;
  final String architecture;
  final String status;
  final DateTime? lastSeenAt;
  final bool hasSnapshot;

  const EndpointAgentRecord({
    required this.id,
    required this.hostname,
    required this.operatingSystem,
    required this.osRelease,
    required this.architecture,
    required this.status,
    required this.lastSeenAt,
    required this.hasSnapshot,
  });

  factory EndpointAgentRecord.fromJson(Map<String, dynamic> json) {
    return EndpointAgentRecord(
      id: json['id'] as String,
      hostname: json['hostname'] as String? ?? 'Unknown host',
      operatingSystem: json['operating_system'] as String? ?? 'Unknown OS',
      osRelease: json['os_release'] as String? ?? '',
      architecture: json['architecture'] as String? ?? '',
      status: json['status'] as String? ?? 'unknown',
      lastSeenAt: json['last_seen_at'] == null
          ? null
          : DateTime.tryParse(json['last_seen_at'] as String),
      hasSnapshot: json['has_snapshot'] as bool? ?? false,
    );
  }
}

class EndpointApiClient {
  final http.Client _client;
  EndpointApiClient({http.Client? client}) : _client = client ?? SessionHttpClient();

  Uri _uri(String path) => Uri.parse('$apiBaseUrl$path');

  dynamic _decode(http.Response response) {
    dynamic data;
    try {
      data = jsonDecode(response.body);
    } on FormatException {
      throw Exception('Endpoint API returned invalid JSON.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final detail = data is Map ? data['detail'] : null;
      throw Exception(detail?.toString() ?? 'Endpoint API request failed.');
    }
    return data;
  }

  Future<List<EndpointAgentRecord>> listAgents() async {
    final response = await _client
        .get(
          _uri('/endpoint/agents'),
          headers: const {'Accept': 'application/json'},
        )
        .timeout(const Duration(seconds: 15));
    final data = _decode(response) as List<dynamic>;
    return data
        .map(
          (item) => EndpointAgentRecord.fromJson(item as Map<String, dynamic>),
        )
        .toList();
  }

  Future<Map<String, dynamic>> getSnapshot(String agentId) async {
    final response = await _client
        .get(
          _uri('/endpoint/agents/$agentId/snapshot'),
          headers: const {'Accept': 'application/json'},
        )
        .timeout(const Duration(seconds: 20));
    return Map<String, dynamic>.from(_decode(response) as Map);
  }

  void close() => _client.close();
}
