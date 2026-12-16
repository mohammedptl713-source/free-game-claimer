import 'package:flutter/material.dart';

import 'database_service.dart';

enum GlassAccent {
  ocean,
  violet,
  emerald,
  sunset,
  rose;

  String get label => switch (this) {
        GlassAccent.ocean => 'Blue',
        GlassAccent.violet => 'Indigo',
        GlassAccent.emerald => 'Mint',
        GlassAccent.sunset => 'Orange',
        GlassAccent.rose => 'Pink',
      };

  Color get primaryDark => switch (this) {
        GlassAccent.ocean => const Color(0xFF0A84FF),
        GlassAccent.violet => const Color(0xFF5E5CE6),
        GlassAccent.emerald => const Color(0xFF30D158),
        GlassAccent.sunset => const Color(0xFFFF9F0A),
        GlassAccent.rose => const Color(0xFFFF375F),
      };

  Color get primaryLight => switch (this) {
        GlassAccent.ocean => const Color(0xFF007AFF),
        GlassAccent.violet => const Color(0xFF5856D6),
        GlassAccent.emerald => const Color(0xFF34C759),
        GlassAccent.sunset => const Color(0xFFFF9500),
        GlassAccent.rose => const Color(0xFFFF2D55),
      };

  Color get orbOne => primaryLight;
  Color get orbTwo => primaryDark;
  Color get orbThree => primaryLight;

  static GlassAccent fromName(String value) {
    return GlassAccent.values.firstWhere(
      (e) => e.name == value,
      orElse: () => GlassAccent.ocean,
    );
  }
}

class ThemeController {
  ThemeController._();
  static final ThemeController instance = ThemeController._();

  final ValueNotifier<ThemeMode> mode =
      ValueNotifier<ThemeMode>(ThemeMode.system);
  final ValueNotifier<GlassAccent> accent =
      ValueNotifier<GlassAccent>(GlassAccent.ocean);
  final ValueNotifier<bool> oledBlack = ValueNotifier<bool>(true);
  final ValueNotifier<double> glassBlur = ValueNotifier<double>(20.0);

  Future<void> init() async {
    final savedMode =
        await DatabaseService.instance.getSetting('theme_mode', 'system');
    final savedAccent =
        await DatabaseService.instance.getSetting('glass_accent', 'ocean');
    final savedOled =
        await DatabaseService.instance.getSetting('oled_black', '1');
    final savedBlur =
        await DatabaseService.instance.getSetting('glass_blur', '20');
    mode.value = _parseMode(savedMode);
    accent.value = GlassAccent.fromName(savedAccent);
    oledBlack.value = savedOled == '1';
    glassBlur.value = (double.tryParse(savedBlur) ?? 20.0).clamp(0.0, 28.0);
  }

  Future<void> setMode(ThemeMode newMode) async {
    mode.value = newMode;
    await DatabaseService.instance.setSetting('theme_mode', newMode.name);
  }

  Future<void> setAccent(GlassAccent newAccent) async {
    accent.value = newAccent;
    await DatabaseService.instance.setSetting('glass_accent', newAccent.name);
  }

  Future<void> setOledBlack(bool enabled) async {
    oledBlack.value = enabled;
    await DatabaseService.instance
        .setSetting('oled_black', enabled ? '1' : '0');
  }

  Future<void> setGlassBlur(double sigma) async {
    final clamped = sigma.clamp(0.0, 28.0);
    glassBlur.value = clamped;
    await DatabaseService.instance
        .setSetting('glass_blur', clamped.round().toString());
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
