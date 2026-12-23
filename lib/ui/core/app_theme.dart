import 'package:flutter/material.dart';

/// The three looks the user can pick in Settings.
enum AppThemeChoice { purple, dark, light }

/// One place for the look of the app.
class AppTheme {
  static const Color _seed = Color(0xFF7C4DFF);

  static ThemeData of(AppThemeChoice choice) {
    switch (choice) {
      case AppThemeChoice.purple:
        return _build(_darkBase().copyWith(
          // Deep navy surfaces with purple accents (default).
          surface: const Color(0xFF0B1030),
          surfaceContainerLowest: const Color(0xFF070A22),
          surfaceContainerLow: const Color(0xFF121842),
          surfaceContainer: const Color(0xFF181F52),
          surfaceContainerHigh: const Color(0xFF1F2762),
          surfaceContainerHighest: const Color(0xFF272F70),
        ));
      case AppThemeChoice.dark:
        return _build(_darkBase().copyWith(
          // Plain neutral dark.
          surface: const Color(0xFF121212),
          surfaceContainerLowest: const Color(0xFF0D0D0D),
          surfaceContainerLow: const Color(0xFF1A1A1A),
          surfaceContainer: const Color(0xFF1F1F1F),
          surfaceContainerHigh: const Color(0xFF262626),
          surfaceContainerHighest: const Color(0xFF2E2E2E),
        ));
      case AppThemeChoice.light:
        return _build(ColorScheme.fromSeed(
          seedColor: _seed,
          brightness: Brightness.light,
        ));
    }
  }

  static ColorScheme _darkBase() {
    return ColorScheme.fromSeed(
      seedColor: _seed,
      brightness: Brightness.dark,
    ).copyWith(
      primary: const Color(0xFFA78BFA),
      onPrimary: const Color(0xFF1B0B52),
      primaryContainer: const Color(0xFF3B2A8C),
      onPrimaryContainer: const Color(0xFFE6DEFF),
    );
  }

  static ThemeData _build(ColorScheme scheme) {
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: scheme.surface,
      appBarTheme: const AppBarTheme(centerTitle: false),
    );
  }
}
