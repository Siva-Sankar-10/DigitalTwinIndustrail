import 'dart:convert';

import 'package:http/http.dart' as http;

import 'auth_session.dart';
import 'device_api.dart' show apiBaseUrl;

class SecurityLabApiClient {
  final http.Client _client = SessionHttpClient();

  Future<Map<String, dynamic>> runChecks() async {
    final response = await _client
        .post(Uri.parse('$apiBaseUrl/security/lab-checks/run'))
        .timeout(const Duration(seconds: 30));
    dynamic data;
    try {
      data = jsonDecode(response.body);
    } on FormatException {
      throw Exception('Security lab check returned invalid JSON.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final detail = data is Map ? data['detail'] : null;
      throw Exception(detail?.toString() ?? 'Security lab checks failed.');
    }
    return Map<String, dynamic>.from(data as Map);
  }

  void close() => _client.close();
}
