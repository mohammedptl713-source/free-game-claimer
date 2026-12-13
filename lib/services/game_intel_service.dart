import 'dart:convert';

import 'package:http/http.dart' as http;

class GameIntel {
  final String reviewSummary;
  final int positivePercent;
  final int totalReviews;
  final List<String> genres;
  final List<String> screenshots;
  final String? minPcSpecs;

  const GameIntel({
    required this.reviewSummary,
    required this.positivePercent,
    required this.totalReviews,
    this.genres = const [],
    this.screenshots = const [],
    this.minPcSpecs,
  });
}

class GameIntelService {
  GameIntelService._();
  static final GameIntelService instance = GameIntelService._();

  final Map<String, GameIntel?> _cache = {};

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
      final screenshots = <String>[];
      String? minSpecs;

      if (responses[1].statusCode == 200) {
        final detJson = jsonDecode(responses[1].body) as Map<String, dynamic>;
        final data = detJson[appId]?['data'] as Map<String, dynamic>?;
        if (data != null) {
          final rawGenres = (data['genres'] as List<dynamic>?) ?? const [];
          for (final g in rawGenres.take(4)) {
            final desc = (g as Map<String, dynamic>)['description'] as String?;
            if (desc != null && desc.isNotEmpty) genres.add(desc);
          }
          final rawShots = (data['screenshots'] as List<dynamic>?) ?? const [];
          for (final s in rawShots.take(6)) {
            final thumb = (s as Map<String, dynamic>)['path_thumbnail'] as String?;
            if (thumb != null && thumb.isNotEmpty) screenshots.add(thumb);
          }
          final pcReq = data['pc_requirements'];
          if (pcReq is Map<String, dynamic> && pcReq['minimum'] is String) {
            minSpecs = (pcReq['minimum'] as String)
                .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
                .replaceAll(RegExp(r'<[^>]+>'), '')
                .replaceAll('&nbsp;', ' ')
                .replaceAll(RegExp(r'\n{2,}'), '\n')
                .trim();
          }
        }
      }

      final intel = GameIntel(
        reviewSummary: summary,
        positivePercent: positivePct,
        totalReviews: totalReviews,
        genres: genres,
        screenshots: screenshots,
        minPcSpecs: minSpecs,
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
