import 'package:flutter/material.dart';

import 'app/auth_gate.dart';
import 'app/app_theme.dart';
import 'services/api_server_config.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await ApiServerConfig.initialize();
  runApp(const TwinGuardApp());
}

class TwinGuardApp extends StatefulWidget {
  const TwinGuardApp({super.key});

  @override
  State<TwinGuardApp> createState() => _TwinGuardAppState();
}

class _TwinGuardAppState extends State<TwinGuardApp> {
  ThemeMode _themeMode = ThemeMode.system;

  void _setThemeMode(ThemeMode mode) {
    setState(() => _themeMode = mode);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'TwinGuard Edge',
      debugShowCheckedModeBanner: false,
      theme: TwinGuardTheme.light,
      darkTheme: TwinGuardTheme.dark,
      themeMode: _themeMode,
      home: AuthGate(themeMode: _themeMode, onThemeModeChanged: _setThemeMode),
    );
  }
}
