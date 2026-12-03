import 'dart:convert';

import 'package:http/http.dart' as http;

import 'device_api.dart' show apiBaseUrl;
import 'auth_session.dart';

class SecurityFinding {
  final String id;
  final String title;
  final String severity;
  final String confidence;
  final String observedAt;
  final String hostname;
  final List<String> ipAddresses;
  final String? networkName;
  final int pid;
  final String? processName;
  final String? executablePath;
  final String sha256;
  final String remoteIp;
  final int remotePort;
  final List<String> evidence;
  final String recommendedAction;
  final bool malwareConfirmed;

  const SecurityFinding({
    required this.id,
    required this.title,
    required this.severity,
    required this.confidence,
    required this.observedAt,
    required this.hostname,
    required this.ipAddresses,
    required this.networkName,
    required this.pid,
    required this.processName,
    required this.executablePath,
    required this.sha256,
    required this.remoteIp,
    required this.remotePort,
    required this.evidence,
    required this.recommendedAction,
    required this.malwareConfirmed,
  });

  factory SecurityFinding.fromJson(Map<String, dynamic> json) {
    final device = json['device'] as Map<String, dynamic>? ?? {};
    final process = json['process'] as Map<String, dynamic>? ?? {};
    final remote = json['remote_connection'] as Map<String, dynamic>? ?? {};
    return SecurityFinding(
      id: json['finding_id'] as String? ?? '',
      title: json['title'] as String? ?? 'Suspicious activity',
      severity: json['severity'] as String? ?? 'unknown',
      confidence: json['confidence'] as String? ?? 'unknown',
      observedAt: json['observed_at'] as String? ?? '',
      hostname: device['hostname'] as String? ?? 'Unknown endpoint',
      ipAddresses: (device['ip_addresses'] as List<dynamic>? ?? [])
          .map((value) => value.toString())
          .toList(),
      networkName: device['network_name'] as String?,
      pid: process['pid'] as int? ?? -1,
      processName: process['name'] as String?,
      executablePath: process['executable_path'] as String?,
      sha256: process['sha256'] as String? ?? '',
      remoteIp: remote['ip'] as String? ?? '',
      remotePort: remote['port'] as int? ?? 0,
      evidence: (json['evidence'] as List<dynamic>? ?? [])
          .map((value) => value.toString())
          .toList(),
      recommendedAction: json['recommended_action'] as String? ?? '',
      malwareConfirmed: json['malware_confirmed'] as bool? ?? false,
    );
  }
}

class SecurityFindingsResponse {
  final String status;
  final String message;
  final String coverageNote;
  final List<SecurityFinding> findings;

  const SecurityFindingsResponse({
    required this.status,
    required this.message,
    required this.coverageNote,
    required this.findings,
  });

  factory SecurityFindingsResponse.fromJson(Map<String, dynamic> json) {
    return SecurityFindingsResponse(
      status: json['status'] as String? ?? 'unknown',
      message: json['message'] as String? ?? '',
      coverageNote: json['coverage_note'] as String? ?? '',
      findings: (json['findings'] as List<dynamic>? ?? [])
          .map((item) => SecurityFinding.fromJson(item as Map<String, dynamic>))
          .toList(),
    );
  }
}

class SecurityApiClient {
  final http.Client _client;

  SecurityApiClient({http.Client? client}) : _client = client ?? SessionHttpClient();

  Future<SecurityFindingsResponse> getFindings() async {
    final response = await _client
        .get(
          Uri.parse('$apiBaseUrl/security/findings'),
          headers: const {'Accept': 'application/json'},
        )
        .timeout(const Duration(seconds: 15));

    dynamic decoded;
    try {
      decoded = jsonDecode(response.body);
    } on FormatException {
      throw Exception('Security API returned invalid JSON.');
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      final detail = decoded is Map ? decoded['detail'] : null;
      throw Exception(detail?.toString() ?? 'Security API request failed.');
    }

    return SecurityFindingsResponse.fromJson(decoded as Map<String, dynamic>);
  }

  Future<Map<String, dynamic>> getRiskAssessments() async {
    final response = await _client
        .get(
          Uri.parse('$apiBaseUrl/security/risk-assessments'),
          headers: const {'Accept': 'application/json'},
        )
        .timeout(const Duration(seconds: 15));
    dynamic decoded;
    try {
      decoded = jsonDecode(response.body);
    } on FormatException {
      throw Exception('Risk assessment API returned invalid JSON.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final detail = decoded is Map ? decoded['detail'] : null;
      throw Exception(detail?.toString() ?? 'Risk assessment request failed.');
    }
    return Map<String, dynamic>.from(decoded as Map);
  }

  void close() => _client.close();
}
