import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/free_game.dart';

class DiscoveryService {
  static const _steamSpecialsEndpoint =
      'https://store.steampowered.com/search/results/?query&start=0&count=50&maxprice=free&specials=1&infinite=1';

  static const _gamerPowerEndpoint =
      'https://www.gamerpower.com/api/giveaways';

  final http.Client _client;

  DiscoveryService({http.Client? client}) : _client = client ?? http.Client();

  Future<List<FreeGame>> discoverAllFreeGames({
    String countryCode = 'IN',
    bool includeExtraStores = true,
  }) async {
    final results = await Future.wait([
      _fetchEpicFreeGames(countryCode: countryCode).catchError((_) => <FreeGame>[]),
      _fetchSteamFreeGames().catchError((_) => <FreeGame>[]),
      if (includeExtraStores)
        _fetchGamerPowerGiveaways().catchError((_) => <FreeGame>[]),
    ]);

    final combined = <FreeGame>[];
    final seenTitleKeys = <String>{};

    for (final list in results) {
      for (final game in list) {
        final key =
            '${game.platform.name}:${game.title.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '')}';
        if (seenTitleKeys.add(key)) {
          combined.add(game);
        }
      }
    }

    return combined;
  }

  Future<List<FreeGame>> _fetchEpicFreeGames({required String countryCode}) async {
    final url =
        'https://store-site-backend-static.ak.epicgames.com/freeGamesPromotions?locale=en-US&country=$countryCode&allowCountries=$countryCode';
    final response = await _client.get(
      Uri.parse(url),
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
      final promotions = item['promotions'] as Map<String, dynamic>?;
      if (promotions == null) continue;

      final activePromo = _findPromoWindow(
        (promotions['promotionalOffers'] as List<dynamic>?) ?? const [],
        now,
        requireActive: true,
      );
      final upcomingPromo = activePromo == null
          ? _findPromoWindow(
              (promotions['upcomingPromotionalOffers'] as List<dynamic>?) ?? const [],
              now,
              requireActive: false,
            )
          : null;

      if (activePromo == null && upcomingPromo == null) continue;

      final offerId = (item['id'] as String?) ?? '';
      if (offerId.isEmpty) continue;

      final slug = _resolveEpicSlug(item);
      final storeUrl = slug.isNotEmpty
          ? 'https://store.epicgames.com/en-US/p/$slug'
          : 'https://store.epicgames.com/en-US/free-games';

      final fmtOriginal =
          item['price']?['totalPrice']?['fmtPrice']?['originalPrice'] as String?;
      final cleanPrice =
          (fmtOriginal != null && fmtOriginal != '0' && fmtOriginal.isNotEmpty)
              ? fmtOriginal
              : null;

      final promo = activePromo ?? upcomingPromo!;
      games.add(
        FreeGame(
          platform: StorePlatform.epic,
          externalId: offerId,
          title: (item['title'] as String?) ?? 'Epic Free Game',
          description: (item['description'] as String?) ?? '',
          storeUrl: storeUrl,
          imageUrl: _resolveEpicImage(item),
          originalPrice: cleanPrice,
          isUpcoming: activePromo == null,
          isFreeWeekend: false,
          startsAt: promo.$1.toLocal(),
          expiresAt: promo.$2.toLocal(),
          discoveredAt: DateTime.now(),
        ),
      );
    }

    return games;
  }

  (DateTime, DateTime)? _findPromoWindow(
    List<dynamic> promoGroups,
    DateTime now, {
    required bool requireActive,
  }) {
    for (final group in promoGroups) {
      final offers =
          ((group as Map<String, dynamic>)['promotionalOffers'] as List<dynamic>?) ??
              const [];
      for (final offerRaw in offers) {
        final offer = offerRaw as Map<String, dynamic>;
        final discountPct = offer['discountSetting']?['discountPercentage'];
        final start = DateTime.tryParse((offer['startDate'] as String?) ?? '');
        final end = DateTime.tryParse((offer['endDate'] as String?) ?? '');
        if (discountPct != 0 || start == null || end == null) continue;

        if (requireActive && now.isAfter(start) && now.isBefore(end)) {
          return (start, end);
        }
        if (!requireActive && start.isAfter(now)) {
          return (start, end);
        }
      }
    }
    return null;
  }

  String _resolveEpicSlug(Map<String, dynamic> item) {
    final mappings =
        (item['catalogNs']?['mappings'] as List<dynamic>?) ?? const [];
    if (mappings.isNotEmpty) {
      final pageSlug =
          (mappings.first as Map<String, dynamic>)['pageSlug'] as String?;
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
    for (final preferredType in const [
      'OfferImageWide',
      'DieselStoreFrontWide',
      'Thumbnail',
    ]) {
      for (final imgRaw in images) {
        final img = imgRaw as Map<String, dynamic>;
        if (img['type'] == preferredType && img['url'] is String) {
          return img['url'] as String;
        }
      }
    }
    return images.isNotEmpty
        ? (images.first as Map<String, dynamic>)['url'] as String?
        : null;
  }

  Future<List<FreeGame>> _fetchSteamFreeGames() async {
    final response = await _client.get(
      Uri.parse(_steamSpecialsEndpoint),
      headers: const {
        'Accept': 'application/json',
        'User-Agent': 'LootDrop/6.0',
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
    final origPriceRegex =
        RegExp(r'<div class="discount_original_price">(.*?)</div>', dotAll: true);
    final discountRegex = RegExp(r'-100%');

    final games = <FreeGame>[];
    final seenIds = <String>{};

    for (final match in rowRegex.allMatches(html)) {
      final url = match.group(1) ?? '';
      final appId = match.group(2) ?? '';
      final innerHtml = match.group(3) ?? '';

      if (appId.isEmpty ||
          !discountRegex.hasMatch(innerHtml) ||
          !seenIds.add(appId)) {
        continue;
      }

      final title =
          titleRegex.firstMatch(innerHtml)?.group(1)?.trim() ?? 'Steam App $appId';
      final origPrice = origPriceRegex.firstMatch(innerHtml)?.group(1)?.trim();

      games.add(
        FreeGame(
          platform: StorePlatform.steam,
          externalId: appId,
          title: _decodeHtmlEntities(title),
          description:
              '100% off limited-time Steam giveaway — keep forever once claimed.',
          storeUrl:
              url.isNotEmpty ? url : 'https://store.steampowered.com/app/$appId/',
          imageUrl:
              'https://shared.akamai.steamstatic.com/store_item_assets/steam/apps/$appId/header.jpg',
          originalPrice: origPrice,
          isUpcoming: false,
          isFreeWeekend: false,
          discoveredAt: DateTime.now(),
        ),
      );
    }

    return games;
  }

  Future<List<FreeGame>> _fetchGamerPowerGiveaways() async {
    final response = await _client.get(
      Uri.parse(_gamerPowerEndpoint),
      headers: const {'Accept': 'application/json'},
    );

    if (response.statusCode != 200) return [];

    final decoded = jsonDecode(response.body);
    if (decoded is! List) return [];

    final games = <FreeGame>[];
    for (final raw in decoded.take(35)) {
      final item = raw as Map<String, dynamic>;
      final status = (item['status'] as String?) ?? '';
      if (status.toLowerCase() != 'active') continue;

      final type = ((item['type'] as String?) ?? '').toLowerCase();
      if (type == 'dlc' || type == 'loot') continue;

      final rawTitle = (item['title'] as String?) ?? 'Free Game';
      final isWeekendOrBeta = type.contains('beta') ||
          type.contains('early') ||
          RegExp(r'free weekend|open beta|playtest|trial', caseSensitive: false)
              .hasMatch(rawTitle);

      final platformsStr = ((item['platforms'] as String?) ?? '').toLowerCase();
      final StorePlatform platform;
      if (platformsStr.contains('steam')) {
        platform = StorePlatform.steam;
      } else if (platformsStr.contains('epic')) {
        platform = StorePlatform.epic;
      } else if (platformsStr.contains('gog')) {
        platform = StorePlatform.gog;
      } else {
        platform = StorePlatform.other;
      }

      final cleanTitle = rawTitle
          .replaceAll(
              RegExp(r'\s*\((Steam|Epic Games|GOG|PC)\)\s*(Giveaway|Key)?',
                  caseSensitive: false),
              '')
          .replaceAll(RegExp(r'\s*Giveaway$', caseSensitive: false), '')
          .trim();

      final worth = item['worth'] as String?;
      final cleanWorth =
          (worth != null && worth != 'N/A' && worth.isNotEmpty) ? worth : null;

      final endDateStr = item['end_date'] as String?;
      DateTime? expiresAt;
      if (endDateStr != null && endDateStr != 'N/A') {
        expiresAt = DateTime.tryParse(endDateStr.replaceFirst(' ', 'T'));
      }

      final url = (item['open_giveaway_url'] as String?) ??
          (item['open_giveaway'] as String?) ??
          '';
      if (url.isEmpty) continue;

      games.add(
        FreeGame(
          platform: platform,
          externalId: 'gp_${item['id']}',
          title: cleanTitle.isNotEmpty ? cleanTitle : rawTitle,
          description: (item['description'] as String?) ?? '',
          storeUrl: url,
          imageUrl: item['image'] as String? ?? item['thumbnail'] as String?,
          originalPrice: cleanWorth,
          isUpcoming: false,
          isFreeWeekend: isWeekendOrBeta,
          expiresAt: expiresAt,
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
