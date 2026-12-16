import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'services/background_service.dart';
import 'services/currency_service.dart';
import 'services/database_service.dart';
import 'services/notification_service.dart';
import 'services/theme_controller.dart';
import 'ui/home_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(statusBarColor: Colors.transparent),
  );

  await DatabaseService.instance.init();
  await ThemeController.instance.init();
  await CurrencyService.instance.init();
  await NotificationService.instance.init();
  await BackgroundService.instance.init();

  runApp(const FreeGameClaimerApp());
}

class _IosScrollBehavior extends MaterialScrollBehavior {
  const _IosScrollBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics());
}

class FreeGameClaimerApp extends StatelessWidget {
  const FreeGameClaimerApp({super.key});

  ThemeData _buildIosTheme(Brightness brightness, GlassAccent accent) {
    final isDark = brightness == Brightness.dark;
    final tint = isDark ? accent.primaryDark : accent.primaryLight;
    final surface = isDark ? const Color(0xFF1C1C1E) : const Color(0xFFFFFFFF);
    final bg = isDark ? const Color(0xFF000000) : const Color(0xFFF2F2F7);
    final chipBg = isDark ? const Color(0xFF2C2C2E) : const Color(0xFFE5E5EA);
    final textPrimary = isDark ? Colors.white : Colors.black;

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      scaffoldBackgroundColor: bg,
      splashFactory: NoSplash.splashFactory,
      highlightColor: tint.withOpacity(0.08),
      colorScheme: ColorScheme.fromSeed(
        seedColor: tint,
        primary: tint,
        surface: surface,
        brightness: brightness,
      ),
      pageTransitionsTheme: PageTransitionsTheme(
        builders: {
          TargetPlatform.android: CupertinoPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        },
      ),
      chipTheme: ChipThemeData(
        backgroundColor: chipBg,
        selectedColor: tint,
        side: BorderSide.none,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        labelStyle: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: textPrimary,
        ),
        secondaryLabelStyle: const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: Colors.white,
        ),
        showCheckmark: false,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: tint,
          foregroundColor: Colors.white,
          elevation: 0,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
          textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: tint,
          side: BorderSide(color: tint.withOpacity(0.35), width: 1),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
          textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
      dividerTheme: DividerThemeData(
        thickness: 0.5,
        space: 1,
        color: isDark
            ? const Color(0xFF38383A)
            : const Color(0xFFC6C6C8).withOpacity(0.6),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: ThemeController.instance.mode,
      builder: (_, themeMode, __) {
        return ValueListenableBuilder<GlassAccent>(
          valueListenable: ThemeController.instance.accent,
          builder: (_, accent, __) {
            return MaterialApp(
              title: 'LootDrop',
              debugShowCheckedModeBanner: false,
              scrollBehavior: const _IosScrollBehavior(),
              themeMode: themeMode,
              theme: _buildIosTheme(Brightness.light, accent),
              darkTheme: _buildIosTheme(Brightness.dark, accent),
              home: const HomePage(),
            );
          },
        );
      },
    );
  }
}
