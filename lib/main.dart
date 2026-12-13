import 'package:flutter/material.dart';

import 'services/background_service.dart';
import 'services/currency_service.dart';
import 'services/database_service.dart';
import 'services/notification_service.dart';
import 'services/theme_controller.dart';
import 'ui/home_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await DatabaseService.instance.init();
  await ThemeController.instance.init();
  await CurrencyService.instance.init();
  await NotificationService.instance.init();
  await BackgroundService.instance.init();

  runApp(const FreeGameClaimerApp());
}

class FreeGameClaimerApp extends StatelessWidget {
  const FreeGameClaimerApp({super.key});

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
              themeMode: themeMode,
              theme: ThemeData(
                brightness: Brightness.light,
                colorScheme: ColorScheme.fromSeed(
                  seedColor: accent.primaryLight,
                  brightness: Brightness.light,
                ),
                useMaterial3: true,
              ),
              darkTheme: ThemeData(
                brightness: Brightness.dark,
                colorScheme: ColorScheme.fromSeed(
                  seedColor: accent.primaryDark,
                  brightness: Brightness.dark,
                ),
                useMaterial3: true,
              ),
              home: const HomePage(),
            );
          },
        );
      },
    );
  }
}
