import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/free_game.dart';

class DiscoveryService {
  static const _epicEndpoint =
      'https://store-site-backend-static.ak.epicgames.com/freeGamesPromotions?locale=en-US&country=US&allowCountries=US';

  // Specials filtered to 100%-off limited-time promotions (excludes permanent F2P).
  static const _steamSpecialsEndpoint =
      'https://store.steampowered.com/search/results/?query&start=0&count=50&maxprice=free&specials=1&infinite=1';

  final http.Client _client;

  DiscoveryService({http.Client? client}) : _client = client ?? http.Client();

  Future<List<FreeGame>> discoverAllFreeGames() async {
    final results = await Future.wait([
      _fetchEpicFreeGames().catchError((_) => <FreeGame>[]),
      _fetchSteamFreeGames().catchError((_) => <FreeGame>[]),
    ]);

    return [...results[0], ...results[1]];
  }

  Future<List<FreeGame>> _fetchEpicFreeGames() async {
    final response = await _client.get(
      Uri.parse(_epicEndpoint),
      headers: const {'Accept': 'application/json'},
    );

    if (response.statusCode != 200) return [];

    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    final elements = ((decoded['data']?['Catalog']?['searchStore']?['elements'])
            as List<dynamic>?) ??
        const [];

    final now = DateTime.now().toUtc();
    final games = <FreeGame>[];

    for (final raw in elements) {
      final item = raw as Map<String, dynamic>;
      final promoGroups =
          (item['promotions']?['promotionalOffers'] as List<dynamic>?) ??
              const [];

      DateTime? activeEndDate;
      var isCurrentlyFree = false;

      for (final group in promoGroups) {
        final offers =
            ((group as Map<String, dynamic>)['promotionalOffers'] as List<dynamic>?) ??
                const [];
        for (final offerRaw in offers) {
          final offer = offerRaw as Map<String, dynamic>;
          final discountPct = offer['discountSetting']?['discountPercentage'];
          final start = DateTime.tryParse((offer['startDate'] as String?) ?? '');
          final end = DateTime.tryParse((offer['endDate'] as String?) ?? '');

          if (discountPct == 0 &&
              start != null &&
              end != null &&
              now.isAfter(start) &&
              now.isBefore(end)) {
            isCurrentlyFree = true;
            activeEndDate = end.toLocal();
            break;
          }
        }
        if (isCurrentlyFree) break;
      }

      if (!isCurrentlyFree) continue;

      final offerId = (item['id'] as String?) ?? '';
      if (offerId.isEmpty) continue;

      final slug = _resolveEpicSlug(item);
      final storeUrl = slug.isNotEmpty
          ? 'https://store.epicgames.com/en-US/p/$slug'
          : 'https://store.epicgames.com/en-US/free-games';

      games.add(
        FreeGame(
          platform: StorePlatform.epic,
          externalId: offerId,
          title: (item['title'] as String?) ?? 'Epic Free Game',
          description: (item['description'] as String?) ?? '',
          storeUrl: storeUrl,
          imageUrl: _resolveEpicImage(item),
          expiresAt: activeEndDate,
          discoveredAt: DateTime.now(),
        ),
      );
    }

    return games;
  }

  String _resolveEpicSlug(Map<String, dynamic> item) {
    final mappings = (item['catalogNs']?['mappings'] as List<dynamic>?) ?? const [];
    if (mappings.isNotEmpty) {
      final pageSlug = (mappings.first as Map<String, dynamic>)['pageSlug'] as String?;
      if (pageSlug != null && pageSlug.isNotEmpty) return pageSlug;
    }
    final productSlug = item['productSlug'] as String?;
    if (productSlug != null && productSlug.isNotEmpty) {
      return productSlug.split('/').first;
    }
    return '';
  }

  String? _resolveEpicImage(Map<String, dynamic> item) {
    final images = (item['keyImages'] as List<dynamic>?) ?? const [];
    for (final preferredType in const ['OfferImageWide', 'DieselStoreFrontWide', 'Thumbnail']) {
      for (final imgRaw in images) {
        final img = imgRaw as Map<String, dynamic>;
        if (img['type'] == preferredType && img['url'] is String) {
          return img['url'] as String;
        }
      }
    }
    return images.isNotEmpty ? (images.first as Map<String, dynamic>)['url'] as String? : null;
  }

  Future<List<FreeGame>> _fetchSteamFreeGames() async {
    final response = await _client.get(
      Uri.parse(_steamSpecialsEndpoint),
      headers: const {
        'Accept': 'application/json',
        'User-Agent': 'FreeGameClaimer/1.0',
      },
    );

    if (response.statusCode != 200) return [];

    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    final html = (decoded['results_html'] as String?) ?? '';
    if (html.isEmpty) return [];

    final rowRegex = RegExp(
      r'<a[^>]+href="([^"]+)"[^>]*data-ds-appid="(\d+)"[^>]*>(.*?)</a>',
      dotAll: true,
    );
    final titleRegex = RegExp(r'<span class="title">(.*?)</span>', dotAll: true);
    final imgRegex = RegExp(r'<img[^>]+src="([^"]+)"');
    final discountRegex = RegExp(r'-100%');

    final games = <FreeGame>[];
    final seenIds = <String>{};

    for (final match in rowRegex.allMatches(html)) {
      final url = match.group(1) ?? '';
      final appId = match.group(2) ?? '';
      final innerHtml = match.group(3) ?? '';

      // Confirm it is a 100%-off promotion rather than an unrelated listing.
      if (appId.isEmpty || !discountRegex.hasMatch(innerHtml) || !seenIds.add(appId)) {
        continue;
      }

      final title = titleRegex.firstMatch(innerHtml)?.group(1)?.trim() ?? 'Steam App $appId';
      final imageUrl = imgRegex.firstMatch(innerHtml)?.group(1);

      games.add(
        FreeGame(
          platform: StorePlatform.steam,
          externalId: appId,
          title: _decodeHtmlEntities(title),
          description: '100% off limited-time Steam promotion',
          storeUrl: url.isNotEmpty ? url : 'https://store.steampowered.com/app/$appId/',
          imageUrl: imageUrl,
          discoveredAt: DateTime.now(),
        ),
      );
    }

    return games;
  }

  String _decodeHtmlEntities(String input) {
    return input
        .replaceAll('&amp;', '&')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>');
  }
}
