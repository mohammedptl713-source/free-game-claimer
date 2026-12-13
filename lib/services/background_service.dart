import 'dart:async';

import 'database_service.dart';
import 'discovery_service.dart';
import 'notification_service.dart';

class BackgroundService {
  BackgroundService._();
  static final BackgroundService instance = BackgroundService._();

  Timer? _syncTimer;

  Future<void> init({void Function()? onSyncComplete}) async {
    _syncTimer?.cancel();
    _syncTimer = Timer.periodic(const Duration(hours: 6), (_) async {
      try {
        final discovery = DiscoveryService();
        final offers = await discovery.discoverAllFreeGames();
        final newlyAdded = await DatabaseService.instance.upsertDiscoveredGames(offers);
        await NotificationService.instance.notifyNewGames(newlyAdded);
        onSyncComplete?.call();
      } catch (_) {}
    });
  }

  void dispose() {
    _syncTimer?.cancel();
  }
}
