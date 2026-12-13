import 'package:flutter/material.dart';

import 'database_service.dart';

class ThemeController {
  ThemeController._();
  static final ThemeController instance = ThemeController._();

  final ValueNotifier<ThemeMode> mode = ValueNotifier<ThemeMode>(ThemeMode.system);

  Future<void> init() async {
    final saved = await DatabaseService.instance.getSetting('theme_mode', 'system');
    mode.value = _parseMode(saved);
  }

  Future<void> setMode(ThemeMode newMode) async {
    mode.value = newMode;
    await DatabaseService.instance.setSetting('theme_mode', newMode.name);
  }

  Future<void> cycleMode() async {
    final next = switch (mode.value) {
      ThemeMode.system => ThemeMode.dark,
      ThemeMode.dark => ThemeMode.light,
      ThemeMode.light => ThemeMode.system,
    };
    await setMode(next);
  }

  ThemeMode _parseMode(String value) {
    return switch (value) {
      'dark' => ThemeMode.dark,
      'light' => ThemeMode.light,
      _ => ThemeMode.system,
    };
  }
}
