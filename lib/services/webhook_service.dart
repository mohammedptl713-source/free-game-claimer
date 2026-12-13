import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/free_game.dart';
import 'database_service.dart';

class WebhookService {
  WebhookService._();
  static final WebhookService instance = WebhookService._();

  Future<bool> sendGamesToDiscord(List<FreeGame> games) async {
    if (games.isEmpty) return false;
    final url =
        (await DatabaseService.instance.getSetting('discord_webhook', '')).trim();
    if (url.isEmpty || !url.startsWith('http')) return false;

    final embeds = games.take(5).map((g) {
      final price =
          g.originalPrice != null ? '${g.originalPrice} → **FREE**' : '**100% FREE**';
      return {
        'title': '${g.title} (${g.platform.label})',
        'url': g.storeUrl,
        'description':
            '$price\n${g.description.isNotEmpty ? g.description : "Limited-time free giveaway spotted by LootDrop."}',
        'color': g.platform == StorePlatform.steam ? 3718648 : 11032055,
        if (g.imageUrl != null) 'image': {'url': g.imageUrl},
        'footer': {'text': 'Sent via LootDrop'},
      };
    }).toList();

    try {
      final resp = await http.post(
        Uri.parse(url),
        headers: const {'Content-Type': 'application/json'},
        body: jsonEncode({
          'username': 'LootDrop Alerts',
          'embeds': embeds,
        }),
      );
      return resp.statusCode >= 200 && resp.statusCode < 300;
    } catch (_) {
      return false;
    }
  }
}
