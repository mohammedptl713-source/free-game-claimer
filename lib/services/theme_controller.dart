import 'package:flutter/material.dart';

import 'database_service.dart';

enum GlassAccent {
  ocean,
  violet,
  emerald,
  sunset,
  rose;

  String get label => switch (this) {
        GlassAccent.ocean => 'Ocean',
        GlassAccent.violet => 'Violet',
        GlassAccent.emerald => 'Emerald',
        GlassAccent.sunset => 'Sunset',
        GlassAccent.rose => 'Rose',
      };

  Color get primaryDark => switch (this) {
        GlassAccent.ocean => const Color(0xFF38BDF8),
        GlassAccent.violet => const Color(0xFFA855F7),
        GlassAccent.emerald => const Color(0xFF34D399),
        GlassAccent.sunset => const Color(0xFFFB923C),
        GlassAccent.rose => const Color(0xFFFB7185),
      };

  Color get primaryLight => switch (this) {
        GlassAccent.ocean => const Color(0xFF0284C7),
        GlassAccent.violet => const Color(0xFF7C3AED),
        GlassAccent.emerald => const Color(0xFF059669),
        GlassAccent.sunset => const Color(0xFFEA580C),
        GlassAccent.rose => const Color(0xFFE11D48),
      };

  Color get orbOne => switch (this) {
        GlassAccent.ocean => const Color(0xFF0EA5E9),
        GlassAccent.violet => const Color(0xFF8B5CF6),
        GlassAccent.emerald => const Color(0xFF10B981),
        GlassAccent.sunset => const Color(0xFFF97316),
        GlassAccent.rose => const Color(0xFFF43F5E),
      };

  Color get orbTwo => switch (this) {
        GlassAccent.ocean => const Color(0xFFA855F7),
        GlassAccent.violet => const Color(0xFFEC4899),
        GlassAccent.emerald => const Color(0xFF06B6D4),
        GlassAccent.sunset => const Color(0xFFEAB308),
        GlassAccent.rose => const Color(0xFFA855F7),
      };

  Color get orbThree => switch (this) {
        GlassAccent.ocean => const Color(0xFF10B981),
        GlassAccent.violet => const Color(0xFF38BDF8),
        GlassAccent.emerald => const Color(0xFF84CC16),
        GlassAccent.sunset => const Color(0xFFEF4444),
        GlassAccent.rose => const Color(0xFFFB923C),
      };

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
  final ValueNotifier<bool> oledBlack = ValueNotifier<bool>(false);
  final ValueNotifier<double> glassBlur = ValueNotifier<double>(18.0);

  Future<void> init() async {
    final savedMode =
        await DatabaseService.instance.getSetting('theme_mode', 'system');
    final savedAccent =
        await DatabaseService.instance.getSetting('glass_accent', 'ocean');
    final savedOled =
        await DatabaseService.instance.getSetting('oled_black', '0');
    final savedBlur =
        await DatabaseService.instance.getSetting('glass_blur', '18');
    mode.value = _parseMode(savedMode);
    accent.value = GlassAccent.fromName(savedAccent);
    oledBlack.value = savedOled == '1';
    glassBlur.value = (double.tryParse(savedBlur) ?? 18.0).clamp(0.0, 28.0);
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
