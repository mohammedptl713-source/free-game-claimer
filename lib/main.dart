import 'package:flutter/material.dart';

import 'services/background_service.dart';
import 'services/database_service.dart';
import 'services/notification_service.dart';
import 'ui/home_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await DatabaseService.instance.init();
  await NotificationService.instance.init();
  await BackgroundService.instance.init();

  runApp(const FreeGameClaimerApp());
}

class FreeGameClaimerApp extends StatelessWidget {
  const FreeGameClaimerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'LootDrop — Free Game Claimer',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF0B0E14),
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF38BDF8),
          brightness: Brightness.dark,
          surface: const Color(0xFF141923),
        ),
        useMaterial3: true,
      ),
      home: const HomePage(),
    );
  }
}
