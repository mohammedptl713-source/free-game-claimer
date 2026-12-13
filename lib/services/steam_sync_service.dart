import 'package:http/http.dart' as http;

import '../models/free_game.dart';
import 'database_service.dart';

class SteamSyncService {
  SteamSyncService._();
  static final SteamSyncService instance = SteamSyncService._();

  /// Reads a user's public Steam games XML feed (no API key required)
  /// and auto-marks any matching Steam giveaways in SQLite as Claimed.
  Future<int> syncOwnedSteamGames(String profileInput) async {
    final cleaned = profileInput.trim();
    if (cleaned.isEmpty) return 0;

    final Uri xmlUri;
    if (RegExp(r'^\d{17}$').hasMatch(cleaned)) {
      xmlUri = Uri.parse('https://steamcommunity.com/profiles/$cleaned/games/?tab=all&xml=1');
    } else {
      final vanity = cleaned
          .replaceAll(RegExp(r'^https?://steamcommunity\.com/(id|profiles)/'), '')
          .split('/')
          .first;
      if (RegExp(r'^\d{17}$').hasMatch(vanity)) {
        xmlUri = Uri.parse('https://steamcommunity.com/profiles/$vanity/games/?tab=all&xml=1');
      } else {
        xmlUri = Uri.parse('https://steamcommunity.com/id/$vanity/games/?tab=all&xml=1');
      }
    }

    final resp = await http.get(xmlUri);
    if (resp.statusCode != 200) return 0;

    final ownedAppIds = RegExp(r'<appID>(\d+)</appID>')
        .allMatches(resp.body)
        .map((m) => m.group(1)!)
        .toSet();

    if (ownedAppIds.isEmpty) return 0;

    final allGames = await DatabaseService.instance.getAllGames();
    var matched = 0;
    for (final game in allGames) {
      if (game.platform == StorePlatform.steam &&
          game.status != ClaimStatus.claimed &&
          ownedAppIds.contains(game.externalId)) {
        await DatabaseService.instance.updateClaimStatus(
          platform: game.platform,
          externalId: game.externalId,
          status: ClaimStatus.claimed,
        );
        matched++;
      }
    }
    return matched;
  }
}
