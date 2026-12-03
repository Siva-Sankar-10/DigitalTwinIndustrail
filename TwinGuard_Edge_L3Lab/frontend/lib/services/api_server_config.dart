import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ApiServerConfig {
  ApiServerConfig._();

  static const _storageKey = 'twinguard_api_base_url';
  static const _compiledUrl = String.fromEnvironment(
    'TWINGUARD_API_BASE_URL',
    defaultValue: '',
  );
  static String? _savedUrl;

  static Future<void> initialize() async {
    final prefs = await SharedPreferences.getInstance();
    _savedUrl = prefs.getString(_storageKey);
  }

  static String get baseUrl => _savedUrl ?? defaultBaseUrl;

  static String get defaultBaseUrl {
    if (_compiledUrl.isNotEmpty) return _compiledUrl;
    if (kIsWeb) {
      final uri = Uri.base;
      final isLocalFlutterDevServer =
          (uri.host == 'localhost' || uri.host == '127.0.0.1') &&
          uri.port != 8765;
      if (isLocalFlutterDevServer) return 'http://127.0.0.1:8765/api/v1';
      return '${uri.origin}/api/v1';
    }
    if (defaultTargetPlatform == TargetPlatform.android) {
      // Android emulator bridge to the host machine; physical phones can
      // replace this with the computer's LAN address on the sign-in page.
      return 'http://10.0.2.2:8765/api/v1';
    }
    return 'http://127.0.0.1:8765/api/v1';
  }

  static Future<void> save(String rawUrl) async {
    final normalized = normalize(rawUrl);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_storageKey, normalized);
    _savedUrl = normalized;
  }

  static String normalize(String rawUrl) {
    final value = rawUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final parsed = Uri.tryParse(value);
    if (parsed == null ||
        !parsed.hasScheme ||
        !{'http', 'https'}.contains(parsed.scheme.toLowerCase()) ||
        parsed.host.isEmpty ||
        parsed.userInfo.isNotEmpty ||
        parsed.hasQuery ||
        parsed.hasFragment ||
        (parsed.path.isNotEmpty &&
            parsed.path != '/' &&
            parsed.path != '/api/v1')) {
      throw const FormatException(
        'Enter a server address such as http://192.168.1.20:8765 or https://lab.example.com.',
      );
    }
    return '${parsed.origin}/api/v1';
  }
}
