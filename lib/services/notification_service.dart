import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../models/free_game.dart';
import 'database_service.dart';

class NotificationService {
  NotificationService._();
  static final NotificationService instance = NotificationService._();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  bool _initialized = false;

  Future<void> init() async {
    if (_initialized) return;

    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    const settings = InitializationSettings(android: androidInit);
    await _plugin.initialize(settings);

    await _plugin
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>()
        ?.requestNotificationsPermission();

    _initialized = true;
  }

  Future<bool> _isQuietHoursNow() async {
    final start = int.tryParse(await DatabaseService.instance
            .getSetting('quiet_start_hour', '23')) ??
        23;
    final end = int.tryParse(await DatabaseService.instance
            .getSetting('quiet_end_hour', '8')) ??
        8;
    if (start == end) return false;
    final hour = DateTime.now().hour;
    if (start > end) {
      return hour >= start || hour < end;
    }
    return hour >= start && hour < end;
  }

  Future<void> notifyNewGames(List<FreeGame> newGames) async {
    if (!_initialized || newGames.isEmpty) return;
    if (await _isQuietHoursNow()) return;

    final title = newGames.length == 1
        ? 'New Free Game: ${newGames.first.title}'
        : '${newGames.length} New Free Games Available';
    final body =
        newGames.map((g) => '${g.platform.label}: ${g.title}').join(' • ');

    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        'free_games_channel',
        'Free Game Alerts',
        channelDescription:
            'Alerts when new 100% free games drop on Steam, Epic, or GOG.',
        importance: Importance.high,
        priority: Priority.high,
      ),
    );

    await _plugin.show(1001, title, body, details);
  }

  Future<void> sendTestNotification() async {
    if (!_initialized) await init();

    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        'free_games_channel',
        'Free Game Alerts',
        channelDescription:
            'Alerts when new 100% free games drop on Steam, Epic, or GOG.',
        importance: Importance.high,
        priority: Priority.high,
      ),
    );

    await _plugin.show(
      1002,
      'LootDrop Alerts Active',
      'Background checks & expiry alerts are armed!',
      details,
    );
  }
}
