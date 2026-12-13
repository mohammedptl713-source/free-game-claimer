import 'dart:async';

import 'database_service.dart';
import 'discovery_service.dart';
import 'notification_service.dart';
import 'widget_bridge.dart';

class BackgroundService {
  BackgroundService._();
  static final BackgroundService instance = BackgroundService._();

  Timer? _syncTimer;

  Future<void> init({void Function()? onSyncComplete}) async {
    final hoursStr = await DatabaseService.instance.getSetting('sync_hours', '6');
    final hours = int.tryParse(hoursStr) ?? 6;
    await reschedule(hours: hours, onSyncComplete: onSyncComplete);
  }

  Future<void> reschedule({
    required int hours,
    void Function()? onSyncComplete,
  }) async {
    _syncTimer?.cancel();
    _syncTimer = Timer.periodic(Duration(hours: hours), (_) async {
      try {
        final country =
            await DatabaseService.instance.getSetting('epic_country', 'IN');
        final extra =
            await DatabaseService.instance.getSetting('extra_stores', '1') == '1';
        final discovery = DiscoveryService();
        final offers = await discovery.discoverAllFreeGames(
          countryCode: country,
          includeExtraStores: extra,
        );
        final newlyAdded =
            await DatabaseService.instance.upsertDiscoveredGames(offers);
        await NotificationService.instance.notifyNewGames(newlyAdded);
        final all = await DatabaseService.instance.getAllGames();
        await WidgetBridge.updateHomeWidget(all);
        onSyncComplete?.call();
      } catch (_) {}
    });
  }

  void dispose() {
    _syncTimer?.cancel();
  }
}
