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
  final String? steamAppId;
  final String reviewSummary;
  final int positivePercent;
  final int totalReviews;
  final List<String> genres;
  final List<String> categories;
  final List<String> screenshots;
  final String? minPcSpecs;
  final int? minRamGb;
  final int? storageGb;
  final int? currentPlayers;
  final String? latestNewsTitle;
  final DateTime? latestNewsDate;

  const GameIntel({
    this.steamAppId,
    required this.reviewSummary,
    required this.positivePercent,
    required this.totalReviews,
    this.genres = const [],
    this.categories = const [],
    this.screenshots = const [],
    this.minPcSpecs,
    this.minRamGb,
    this.storageGb,
    this.currentPlayers,
    this.latestNewsTitle,
    this.latestNewsDate,
  });

  /// 0-100 composite Loot Score combining review sentiment and community volume.
  int get lootScore {
    if (totalReviews == 0) return 65;
    final volumeBonus = totalReviews >= 5000
        ? 10
        : totalReviews >= 500
            ? 6
            : totalReviews >= 50
                ? 3
                : 0;
    return ((positivePercent * 0.9) + volumeBonus).round().clamp(10, 100);
  }

  String get lootScoreLabel {
    final s = lootScore;
    if (s >= 88) return 'Must Claim';
    if (s >= 75) return 'Great Pick';
    if (s >= 60) return 'Solid';
    return 'Mixed';
  }

  String? estimateDownloadTime(int speedMbps) {
    if (storageGb == null || storageGb! <= 0 || speedMbps <= 0) return null;
    final totalSeconds = (storageGb! * 8000) / speedMbps;
    final mins = (totalSeconds / 60).round();
    if (mins < 1) return '< 1 min';
    if (mins < 60) return '~${mins}m';
    final h = mins ~/ 60;
    final m = mins % 60;
    return '~${h}h ${m}m';
  }

  PcCompatResult evaluateForPc({required int userRamGb, required String gpuTier}) {
    if (minPcSpecs == null || minPcSpecs!.isEmpty) {
      return const PcCompatResult(
        level: PcCompatLevel.unknown,
        label: 'Specs N/A',
        reason: 'No minimum PC specs listed.',
      );
    }

    final lower = minPcSpecs!.toLowerCase();
    final needsHighGpu =
        RegExp(r'rtx\s*(2070|2080|30|40|50)|rx\s*(67|68|69|77|78|79)')
            .hasMatch(lower);
    final needsMidGpu =
        RegExp(r'gtx\s*(1060|1070|1080|1650|1660)|rtx\s*2060|rx\s*(570|580|590|5600|6600)')
            .hasMatch(lower);
    final reqRam = minRamGb ?? 4;

    if (userRamGb < reqRam) {
      return PcCompatResult(
        level: PcCompatLevel.mayStruggle,
        label: 'Check RAM',
        reason: 'Needs ${reqRam}GB RAM (profile: ${userRamGb}GB).',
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
      reason: 'Fits ${userRamGb}GB RAM & ${gpuTier.toUpperCase()} GPU profile.',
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
        http.get(Uri.parse(
            'https://api.steampowered.com/ISteamUserStats/GetNumberOfCurrentPlayers/v1/?appid=$appId')),
        http.get(Uri.parse(
            'https://api.steampowered.com/ISteamNews/GetNewsForApp/v2/?appid=$appId&count=1&maxlength=120')),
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
      final categories = <String>[];
      final screenshots = <String>[];
      String? minSpecs;
      int? minRamGb;
      int? storageGb;

      if (responses[1].statusCode == 200) {
        final detJson = jsonDecode(responses[1].body) as Map<String, dynamic>;
        final data = detJson[appId]?['data'] as Map<String, dynamic>?;
        if (data != null) {
          final rawGenres = (data['genres'] as List<dynamic>?) ?? const [];
          for (final g in rawGenres.take(4)) {
            final desc = (g as Map<String, dynamic>)['description'] as String?;
            if (desc != null && desc.isNotEmpty) genres.add(desc);
          }
          final rawCats = (data['categories'] as List<dynamic>?) ?? const [];
          for (final c in rawCats) {
            final desc = (c as Map<String, dynamic>)['description'] as String?;
            if (desc != null &&
                (desc.contains('Co-op') ||
                    desc.contains('Multi-player') ||
                    desc.contains('Controller') ||
                    desc.contains('Single-player'))) {
              if (!categories.contains(desc) && categories.length < 4) {
                categories.add(desc);
              }
            }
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
            final diskMatch =
                RegExp(r'(\d+)\s*GB\s*(available|free|hard|disk|storage)',
                        caseSensitive: false)
                    .firstMatch(minSpecs);
            if (diskMatch != null) {
              storageGb = int.tryParse(diskMatch.group(1)!);
            }
          }
        }
      }

      int? currentPlayers;
      if (responses[2].statusCode == 200) {
        final pJson = jsonDecode(responses[2].body) as Map<String, dynamic>;
        final count = pJson['response']?['player_count'];
        if (count is int && count > 0) currentPlayers = count;
      }

      String? latestNewsTitle;
      DateTime? latestNewsDate;
      if (responses[3].statusCode == 200) {
        final nJson = jsonDecode(responses[3].body) as Map<String, dynamic>;
        final items =
            (nJson['appnews']?['newsitems'] as List<dynamic>?) ?? const [];
        if (items.isNotEmpty) {
          final first = items.first as Map<String, dynamic>;
          latestNewsTitle = first['title'] as String?;
          final epoch = first['date'] as int?;
          if (epoch != null) {
            latestNewsDate =
                DateTime.fromMillisecondsSinceEpoch(epoch * 1000);
          }
        }
      }

      final intel = GameIntel(
        steamAppId: appId,
        reviewSummary: summary,
        positivePercent: positivePct,
        totalReviews: totalReviews,
        genres: genres,
        categories: categories,
        screenshots: screenshots,
        minPcSpecs: minSpecs,
        minRamGb: minRamGb,
        storageGb: storageGb,
        currentPlayers: currentPlayers,
        latestNewsTitle: latestNewsTitle,
        latestNewsDate: latestNewsDate,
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
