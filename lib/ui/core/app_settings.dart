import 'dart:ui';

import 'package:flutter/material.dart';

import '../../data/services/settings_store.dart';
import 'app_theme.dart';

/// User settings that change how the whole app looks and reads.
class AppSettings extends ChangeNotifier {
  AppSettings._();
  static final AppSettings instance = AppSettings._();

  /// Purple/navy is the default look.
  AppThemeChoice theme = AppThemeChoice.purple;

  /// 'en', 'tr' or null (follow the device language).
  String? languageOverride;

  bool get turkish =>
      (languageOverride ?? PlatformDispatcher.instance.locale.languageCode) ==
      'tr';

  Future<void> load() async {
    final saved = await SettingsStore.getString('theme_choice');
    if (saved != null) {
      theme = AppThemeChoice.values.firstWhere(
        (c) => c.name == saved,
        orElse: () => AppThemeChoice.purple,
      );
    } else {
      // Older versions saved 'light' / 'dark' / 'system'.
      final old = await SettingsStore.getString('theme_mode');
      if (old == 'light') theme = AppThemeChoice.light;
      if (old == 'dark') theme = AppThemeChoice.dark;
    }
    languageOverride = await SettingsStore.getString('language');
  }

  Future<void> setTheme(AppThemeChoice choice) async {
    theme = choice;
    notifyListeners();
    await SettingsStore.setString('theme_choice', choice.name);
  }

  Future<void> setLanguage(String? code) async {
    languageOverride = code;
    notifyListeners();
    if (code == null) {
      await SettingsStore.remove('language');
    } else {
      await SettingsStore.setString('language', code);
    }
  }
}
