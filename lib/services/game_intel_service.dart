import 'dart:convert';

import 'package:http/http.dart' as http;

enum PcCompatLevel { runsGreat, borderline, mayStruggle, unknown }

class PcCompatResult {
  final PcCompatLevel level;
  final String label;
  final String reason;

  const PcCompatResult({
    required this.level,
    required this.label,
    required this.reason,
  });
}

class GameIntel {
  final String reviewSummary;
  final int positivePercent;
  final int totalReviews;
  final List<String> genres;
  final List<String> screenshots;
  final String? minPcSpecs;
  final int? minRamGb;

  const GameIntel({
    required this.reviewSummary,
    required this.positivePercent,
    required this.totalReviews,
    this.genres = const [],
    this.screenshots = const [],
    this.minPcSpecs,
    this.minRamGb,
  });

  /// Compares the game's parsed minimum specs against the user's saved PC profile.
  PcCompatResult evaluateForPc({required int userRamGb, required String gpuTier}) {
    if (minPcSpecs == null || minPcSpecs!.isEmpty) {
      return const PcCompatResult(
        level: PcCompatLevel.unknown,
        label: 'Specs N/A',
        reason: 'No minimum PC specs listed.',
      );
    }

    final lower = minPcSpecs!.toLowerCase();
    final needsHighGpu = RegExp(r'rtx\s*(2070|2080|30|40|50)|rx\s*(67|68|69|77|78|79)').hasMatch(lower);
    final needsMidGpu = RegExp(r'gtx\s*(1060|1070|1080|1650|1660)|rtx\s*2060|rx\s*(570|580|590|5600|6600)').hasMatch(lower);
    final reqRam = minRamGb ?? 4;

    if (userRamGb < reqRam) {
      return PcCompatResult(
        level: PcCompatLevel.mayStruggle,
        label: 'Check RAM',
        reason: 'Needs ${reqRam}GB RAM (your PC: ${userRamGb}GB).',
      );
    }
    if (gpuTier == 'integrated' && (needsMidGpu || needsHighGpu)) {
      return const PcCompatResult(
        level: PcCompatLevel.mayStruggle,
        label: 'Needs Dedicated GPU',
        reason: 'Requires a dedicated gaming GPU.',
      );
    }
    if (gpuTier == 'entry' && needsHighGpu) {
      return const PcCompatResult(
        level: PcCompatLevel.borderline,
        label: 'Borderline GPU',
        reason: 'Demanding GPU — expect lower settings.',
      );
    }
    return PcCompatResult(
      level: PcCompatLevel.runsGreat,
      label: 'Runs Great',
      reason: 'Fits your ${userRamGb}GB RAM & ${gpuTier.toUpperCase()} GPU profile.',
    );
  }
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
      int? minRamGb;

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
            final ramMatch = RegExp(r'(\d+)\s*GB\s*RAM', caseSensitive: false)
                .firstMatch(minSpecs);
            if (ramMatch != null) {
              minRamGb = int.tryParse(ramMatch.group(1)!);
            }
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
        minRamGb: minRamGb,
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
