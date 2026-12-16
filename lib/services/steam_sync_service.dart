import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/free_game.dart';
import 'database_service.dart';
import 'deals_service.dart';

class SteamSyncService {
  SteamSyncService._();
  static final SteamSyncService instance = SteamSyncService._();

  String _cleanProfile(String input) {
    return input
        .trim()
        .replaceAll(RegExp(r'^https?://steamcommunity\.com/(id|profiles)/'), '')
        .split('/')
        .first;
  }

  /// Reads a user's public Steam games XML feed (no API key required),
  /// marks matching Steam giveaways as Claimed, and syncs hours played.
  Future<int> syncOwnedSteamGames(String profileInput) async {
    final cleaned = _cleanProfile(profileInput);
    if (cleaned.isEmpty) return 0;

    final isId64 = RegExp(r'^\d{17}$').hasMatch(cleaned);
    final xmlUri = Uri.parse(
      isId64
          ? 'https://steamcommunity.com/profiles/$cleaned/games/?tab=all&xml=1'
          : 'https://steamcommunity.com/id/$cleaned/games/?tab=all&xml=1',
    );

    final resp = await http.get(xmlUri);
    if (resp.statusCode != 200) return 0;

    final playtimeByApp = <String, double>{};
    final gameBlocks =
        RegExp(r'<game>([\s\S]*?)</game>').allMatches(resp.body);
    for (final block in gameBlocks) {
      final xml = block.group(1) ?? '';
      final idMatch = RegExp(r'<appID>(\d+)</appID>').firstMatch(xml);
      if (idMatch == null) continue;
      final appId = idMatch.group(1)!;
      final hrsMatch =
          RegExp(r'<hoursOnRecord>([\d.,]+)</hoursOnRecord>').firstMatch(xml);
      final hrs = double.tryParse(
              (hrsMatch?.group(1) ?? '0').replaceAll(',', '')) ??
          0.0;
      playtimeByApp[appId] = hrs;
    }

    if (playtimeByApp.isEmpty) return 0;

    final all = await DatabaseService.instance.getAllGames();
    var synced = 0;
    for (final game in all) {
      if (game.platform == StorePlatform.steam &&
          playtimeByApp.containsKey(game.externalId)) {
        if (game.status != ClaimStatus.claimed) {
          await DatabaseService.instance.updateClaimStatus(
            platform: StorePlatform.steam,
            externalId: game.externalId,
            status: ClaimStatus.claimed,
          );
          synced++;
        }
        final hrs = playtimeByApp[game.externalId] ?? 0;
        if (hrs > 0) {
          await DatabaseService.instance.updatePlaytime(
            platform: StorePlatform.steam,
            externalId: game.externalId,
            playtimeHours: hrs,
          );
        }
      }
    }
    return synced;
  }

  /// Imports up to 20 games from a user's public Steam Wishlist into Price-Watch.
  Future<int> importSteamWishlist(String profileInput) async {
    final cleaned = _cleanProfile(profileInput);
    if (cleaned.isEmpty) return 0;

    final isId64 = RegExp(r'^\d{17}$').hasMatch(cleaned);
    final uri = Uri.parse(
      isId64
          ? 'https://store.steampowered.com/wishlist/profiles/$cleaned/wishlistdata/?p=0'
          : 'https://store.steampowered.com/wishlist/id/$cleaned/wishlistdata/?p=0',
    );

    try {
      final resp = await http
          .get(uri, headers: const {'Accept': 'application/json'})
          .timeout(const Duration(seconds: 10));
      if (resp.statusCode != 200) return 0;
      final decoded = jsonDecode(resp.body);
      if (decoded is! Map<String, dynamic>) return 0;

      var imported = 0;
      for (final entry in decoded.entries.take(15)) {
        final item = entry.value;
        if (item is! Map<String, dynamic>) continue;
        final name = (item['name'] as String?)?.trim() ?? '';
        if (name.isEmpty) continue;
        final matches = await DealsService.instance.searchAnyGame(name);
        if (matches.isEmpty) continue;
        final best = matches.first;
        final target = (best.cheapestPrice * 0.75).clamp(1.0, 50.0);
        await DatabaseService.instance.upsertWatchlistItem(
          WatchlistItem(
            gameId: best.gameId,
            title: best.title,
            thumbUrl: best.thumbUrl ?? (item['capsule'] as String?),
            targetPrice: double.parse(target.toStringAsFixed(2)),
            currentPrice: best.cheapestPrice,
            dealId: best.cheapestDealId,
            updatedAt: DateTime.now(),
          ),
        );
        imported++;
      }
      return imported;
    } catch (_) {
      return 0;
    }
  }
}
