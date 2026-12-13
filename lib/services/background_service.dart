import 'dart:async';
import 'dart:io';

import 'package:workmanager/workmanager.dart';

import 'database_service.dart';
import 'discovery_service.dart';
import 'notification_service.dart';

const String _periodicCheckTask = 'free_game_periodic_check';

@pragma('vm:entry-point')
void callbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    try {
      await DatabaseService.instance.init();
      await NotificationService.instance.init();

      final discovery = DiscoveryService();
      final offers = await discovery.discoverAllFreeGames();
      final newlyAdded = await DatabaseService.instance.upsertDiscoveredGames(offers);
      await NotificationService.instance.notifyNewGames(newlyAdded);
      return true;
    } catch (_) {
      return false;
    }
  });
}

class BackgroundService {
  BackgroundService._();
  static final BackgroundService instance = BackgroundService._();

  Timer? _desktopTimer;

  Future<void> init({void Function()? onDesktopSyncComplete}) async {
    if (Platform.isAndroid) {
      await Workmanager().initialize(callbackDispatcher, isInDebugMode: false);
      await Workmanager().registerPeriodicTask(
        _periodicCheckTask,
        _periodicCheckTask,
        frequency: const Duration(hours: 6),
        constraints: Constraints(networkType: NetworkType.connected),
        existingWorkPolicy: ExistingWorkPolicy.keep,
      );
    } else if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      _desktopTimer?.cancel();
      _desktopTimer = Timer.periodic(const Duration(hours: 6), (_) async {
        final discovery = DiscoveryService();
        final offers = await discovery.discoverAllFreeGames();
        await DatabaseService.instance.upsertDiscoveredGames(offers);
        onDesktopSyncComplete?.call();
      });
    }
  }

  void dispose() {
    _desktopTimer?.cancel();
  }
}
