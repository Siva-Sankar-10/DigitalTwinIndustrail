import 'package:flutter/material.dart';

class TwinGuardTheme {
  static const Color _seed = Color(0xFF36D6B0);

  static ThemeData get dark {
    final scheme =
        ColorScheme.fromSeed(
          seedColor: _seed,
          brightness: Brightness.dark,
        ).copyWith(
          primary: _seed,
          surface: const Color(0xFF111C2F),
          surfaceContainer: const Color(0xFF111C2F),
          surfaceContainerHighest: const Color(0xFF1A2A42),
          outlineVariant: const Color(0xFF34465F),
          onSurface: const Color(0xFFEAF1FA),
          onSurfaceVariant: const Color(0xFF91A2B8),
        );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: const Color(0xFF0A1020),
      cardColor: const Color(0xFF111C2F),
      dividerColor: const Color(0xFF26364D),
      fontFamily: 'Segoe UI',
      appBarTheme: const AppBarTheme(
        backgroundColor: Color(0xFF0A1020),
        foregroundColor: Color(0xFFEAF1FA),
        elevation: 0,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: const Color(0xFF111C2F),
        indicatorColor: _seed.withValues(alpha: 0.18),
        labelTextStyle: WidgetStateProperty.resolveWith<TextStyle?>(
          (states) => TextStyle(
            fontSize: 11,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w700
                : FontWeight.w500,
          ),
        ),
      ),
    );
  }

  static ThemeData get light {
    final scheme =
        ColorScheme.fromSeed(
          seedColor: const Color(0xFF087F6B),
          brightness: Brightness.light,
        ).copyWith(
          primary: const Color(0xFF087F6B),
          surface: const Color(0xFFFFFFFF),
          surfaceContainer: const Color(0xFFFFFFFF),
          surfaceContainerHighest: const Color(0xFFEAF0F6),
          outlineVariant: const Color(0xFFCBD5E1),
          onSurface: const Color(0xFF172334),
          onSurfaceVariant: const Color(0xFF536477),
        );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      brightness: Brightness.light,
      scaffoldBackgroundColor: const Color(0xFFF3F6FA),
      cardColor: Colors.white,
      dividerColor: const Color(0xFFDCE3EB),
      fontFamily: 'Segoe UI',
      appBarTheme: const AppBarTheme(
        backgroundColor: Color(0xFFF3F6FA),
        foregroundColor: Color(0xFF172334),
        elevation: 0,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: Colors.white,
        indicatorColor: const Color(0xFF087F6B).withValues(alpha: 0.13),
        labelTextStyle: WidgetStateProperty.resolveWith<TextStyle?>(
          (states) => TextStyle(
            fontSize: 11,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w700
                : FontWeight.w500,
          ),
        ),
      ),
    );
  }
}
