import 'package:flutter/services.dart';

import '../models/free_game.dart';

class WidgetBridge {
  WidgetBridge._();
  static const _channel = MethodChannel('com.lootdrop/widget');

  static Future<void> updateHomeWidget(List<FreeGame> activeGames) async {
    try {
      final pending = activeGames
          .where((g) => !g.isUpcoming && g.status != ClaimStatus.claimed)
          .toList();
      final featured = pending.isNotEmpty
          ? pending.first
          : (activeGames.isNotEmpty ? activeGames.first : null);

      await _channel.invokeMethod('updateWidget', {
        'title': featured?.title ?? 'All Caught Up!',
        'subtitle': featured != null
            ? '${featured.platform.label} • ${pending.length} free game(s) waiting'
            : 'Open LootDrop to sync latest drops',
      });
    } catch (_) {
      // Safe no-op if widget channel is unavailable.
    }
  }
}
