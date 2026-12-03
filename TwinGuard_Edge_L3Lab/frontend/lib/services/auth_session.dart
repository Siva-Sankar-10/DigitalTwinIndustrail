import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'device_api.dart' show apiBaseUrl;

class AuthSession {
  AuthSession._();
  static final AuthSession instance = AuthSession._();

  String? accessToken;
  Map<String, dynamic>? user;
  final ValueNotifier<Map<String, dynamic>?> changes = ValueNotifier(null);

  bool get isSignedIn => user != null;

  Future<void> loadCurrentUser() async {
    final headers = <String, String>{'Accept': 'application/json'};
    if (accessToken != null) {
      headers['Authorization'] = 'Bearer $accessToken';
    }
    final response = await http
        .get(Uri.parse('$apiBaseUrl/auth/me'), headers: headers)
        .timeout(const Duration(seconds: 10));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      _setUser(null);
      if (response.statusCode == 401 || response.statusCode == 403) return;
      throw Exception(_detail(response.body, 'Authentication service unavailable.'));
    }
    _setUser(Map<String, dynamic>.from(jsonDecode(response.body) as Map));
  }

  Future<void> signIn(String username, String password) async {
    final response = await http
        .post(
          Uri.parse('$apiBaseUrl/auth/login'),
          headers: const {'Accept': 'application/json', 'Content-Type': 'application/json'},
          body: jsonEncode({'username': username, 'password': password}),
        )
        .timeout(const Duration(seconds: 10));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(_detail(response.body, 'Sign-in failed.'));
    }
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    accessToken = data['access_token'] as String?;
    _setUser(Map<String, dynamic>.from(data['user'] as Map));
  }

  void signOut() {
    accessToken = null;
    _setUser(null);
  }

  void _setUser(Map<String, dynamic>? value) {
    user = value;
    changes.value = value;
  }

  Map<String, String> get authorizationHeaders => {
    if (accessToken != null) 'Authorization': 'Bearer $accessToken',
  };

  String _detail(String body, String fallback) {
    try {
      final data = jsonDecode(body);
      if (data is Map && data['detail'] != null) return data['detail'].toString();
    } on FormatException {
      return fallback;
    }
    return fallback;
  }
}

class SessionHttpClient extends http.BaseClient {
  final http.Client _inner = http.Client();

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    request.headers.addAll(AuthSession.instance.authorizationHeaders);
    return _send(request);
  }

  Future<http.StreamedResponse> _send(http.BaseRequest request) async {
    final response = await _inner.send(request);
    if (response.statusCode == 401 && AuthSession.instance.accessToken != null) {
      AuthSession.instance.signOut();
    }
    return response;
  }

  @override
  void close() => _inner.close();
}
