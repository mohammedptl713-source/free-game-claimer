import 'dart:convert';

import 'package:http/http.dart' as http;

class GameIntel {
  final String reviewSummary;
  final int positivePercent;
  final int totalReviews;
  final List<String> genres;
  final String? developer;

  const GameIntel({
    required this.reviewSummary,
    required this.positivePercent,
    required this.totalReviews,
    this.genres = const [],
    this.developer,
  });
}

class GameIntelService {
  GameIntelService._();
  static final GameIntelService instance = GameIntelService._();

  final Map<String, GameIntel?> _cache = {};

  /// Fetches live Steam review score and genres for a game (works for Steam, Epic, and GOG titles).
  Future<GameIntel?> fetchIntel({
    required String title,
    String? knownSteamAppId,
  }) async {
    final cacheKey = knownSteamAppId ?? title.toLowerCase().trim();
    if (_cache.containsKey(cacheKey)) return _cache[cacheKey];

    try {
      String? appId = knownSteamAppId;
      if (appId == null || !RegExp(r'^\d+$').hasMatch(appId)) {
        appId = await _searchSteamAppId(title);
      }
      if (appId == null) {
        _cache[cacheKey] = null;
        return null;
      }

      final responses = await Future.wait([
        http.get(Uri.parse(
            'https://store.steampowered.com/appreviews/$appId?json=1&language=all&purchase_type=all&num_per_page=0')),
        http.get(Uri.parse(
            'https://store.steampowered.com/api/appdetails?appids=$appId&l=english')),
      ]);

      String summary = 'No Reviews Yet';
      int positivePct = 0;
      int totalReviews = 0;

      if (responses[0].statusCode == 200) {
        final revJson = jsonDecode(responses[0].body) as Map<String, dynamic>;
        final q = revJson['query_summary'] as Map<String, dynamic>?;
        if (q != null) {
          summary = (q['review_score_desc'] as String?) ?? summary;
          final pos = (q['total_positive'] as int?) ?? 0;
          totalReviews = (q['total_reviews'] as int?) ?? 0;
          if (totalReviews > 0) {
            positivePct = ((pos / totalReviews) * 100).round();
          }
        }
      }

      final genres = <String>[];
      String? developer;
      if (responses[1].statusCode == 200) {
        final detJson = jsonDecode(responses[1].body) as Map<String, dynamic>;
        final data = detJson[appId]?['data'] as Map<String, dynamic>?;
        if (data != null) {
          final rawGenres = (data['genres'] as List<dynamic>?) ?? const [];
          for (final g in rawGenres.take(4)) {
            final desc = (g as Map<String, dynamic>)['description'] as String?;
            if (desc != null && desc.isNotEmpty) genres.add(desc);
          }
          final devs = (data['developers'] as List<dynamic>?) ?? const [];
          if (devs.isNotEmpty) developer = devs.first as String?;
        }
      }

      final intel = GameIntel(
        reviewSummary: summary,
        positivePercent: positivePct,
        totalReviews: totalReviews,
        genres: genres,
        developer: developer,
      );
      _cache[cacheKey] = intel;
      return intel;
    } catch (_) {
      return null;
    }
  }

  Future<String?> _searchSteamAppId(String title) async {
    final encoded = Uri.encodeQueryComponent(title);
    final resp = await http.get(Uri.parse(
        'https://store.steampowered.com/api/storesearch/?term=$encoded&l=english&cc=US'));
    if (resp.statusCode != 200) return null;

    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    final items = (data['items'] as List<dynamic>?) ?? const [];
    if (items.isEmpty) return null;
    final id = (items.first as Map<String, dynamic>)['id'];
    return id?.toString();
  }
}
