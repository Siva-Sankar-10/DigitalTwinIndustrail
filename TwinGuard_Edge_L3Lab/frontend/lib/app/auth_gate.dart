import 'package:flutter/material.dart';

import 'app_shell.dart';

class AuthGate extends StatelessWidget {
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeModeChanged;

  const AuthGate({
    super.key,
    required this.themeMode,
    required this.onThemeModeChanged,
  });

  @override
  Widget build(BuildContext context) {
    return AppShell(
      themeMode: themeMode,
      onThemeModeChanged: onThemeModeChanged,
    );
  }
}
