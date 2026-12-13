import 'package:flutter/material.dart';

import 'services/background_service.dart';
import 'services/database_service.dart';
import 'services/notification_service.dart';
import 'services/theme_controller.dart';
import 'ui/home_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  try {
    await DatabaseService.instance.init();
    await ThemeController.instance.init();
  } catch (_) {}

  try {
    await NotificationService.instance.init();
  } catch (_) {}

  try {
    await BackgroundService.instance.init();
  } catch (_) {}

  runApp(const FreeGameClaimerApp());
}

class FreeGameClaimerApp extends StatelessWidget {
  const FreeGameClaimerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: ThemeController.instance.mode,
      builder: (_, themeMode, __) {
        return MaterialApp(
          title: 'LootDrop',
          debugShowCheckedModeBanner: false,
          themeMode: themeMode,
          theme: ThemeData(
            brightness: Brightness.light,
            colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xFF0284C7),
              brightness: Brightness.light,
            ),
            useMaterial3: true,
          ),
          darkTheme: ThemeData(
            brightness: Brightness.dark,
            colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xFF38BDF8),
              brightness: Brightness.dark,
            ),
            useMaterial3: true,
          ),
          home: const HomePage(),
        );
      },
    );
  }
}
