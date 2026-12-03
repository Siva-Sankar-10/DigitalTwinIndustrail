import 'dart:convert';

import 'package:http/http.dart' as http;

import 'device_api.dart' show apiBaseUrl;
import 'auth_session.dart';

class L3ApiClient {
  final http.Client _client;
  final String? adminKey;

  L3ApiClient({http.Client? client, this.adminKey})
    : _client = client ?? SessionHttpClient();

  Map<String, String> get _headers => {
    'Accept': 'application/json',
    'Content-Type': 'application/json',
    if (adminKey != null && adminKey!.isNotEmpty) 'X-Admin-Key': adminKey!,
  };

  Future<dynamic> _request(Future<http.Response> responseFuture) async {
    final response = await responseFuture.timeout(const Duration(seconds: 20));
    dynamic decoded;
    try {
      decoded = response.body.isEmpty ? <String, dynamic>{} : jsonDecode(response.body);
    } on FormatException {
      throw Exception('Layer 3 API returned invalid JSON.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final detail = decoded is Map ? decoded['detail'] : null;
      throw Exception(detail?.toString() ?? 'Layer 3 request failed.');
    }
    return decoded;
  }

  Future<List<Map<String, dynamic>>> listDevices() async {
    final result = await _request(
      _client.get(Uri.parse('$apiBaseUrl/l3/devices'), headers: _headers),
    );
    return (result as List<dynamic>)
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();
  }

  Future<Map<String, dynamic>> addDevice(Map<String, dynamic> payload) async {
    final result = await _request(
      _client.post(
        Uri.parse('$apiBaseUrl/l3/devices'),
        headers: _headers,
        body: jsonEncode(payload),
      ),
    );
    return Map<String, dynamic>.from(result as Map);
  }

  Future<Map<String, dynamic>> addMockDevice() async {
    final result = await _request(
      _client.post(
        Uri.parse('$apiBaseUrl/l3/devices/mock'),
        headers: _headers,
      ),
    );
    return Map<String, dynamic>.from(result as Map);
  }

  Future<Map<String, dynamic>> discoverDevices(
    Map<String, dynamic> payload,
  ) async {
    final result = await _request(
      _client.post(
        Uri.parse('$apiBaseUrl/l3/devices/discover'),
        headers: _headers,
        body: jsonEncode(payload),
      ),
    );
    return Map<String, dynamic>.from(result as Map);
  }

  Future<Map<String, dynamic>> pollDevice(String id) async {
    final result = await _request(
      _client.post(
        Uri.parse('$apiBaseUrl/l3/devices/$id/poll'),
        headers: _headers,
      ),
    );
    return Map<String, dynamic>.from(result as Map);
  }

  Future<Map<String, dynamic>> simulateDevice(
    String id,
    Map<String, dynamic> payload,
  ) async {
    final result = await _request(
      _client.post(
        Uri.parse('$apiBaseUrl/l3/devices/$id/simulate'),
        headers: _headers,
        body: jsonEncode(payload),
      ),
    );
    return Map<String, dynamic>.from(result as Map);
  }

  void close() => _client.close();
}
