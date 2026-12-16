import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/free_game.dart';

class TrendingGame {
  final String id;
  final String title;
  final String category; // 'Top Seller' | 'New & Trending' | 'Special' | 'Free-to-Play'
  final String priceLabel;
  final int discountPercent;
  final String? imageUrl;
  final String storeUrl;
  final StorePlatform platform;

  const TrendingGame({
    required this.id,
    required this.title,
    required this.category,
    required this.priceLabel,
    this.discountPercent = 0,
    this.imageUrl,
    required this.storeUrl,
    this.platform = StorePlatform.steam,
  });
}

class DlcOrBundleDeal {
  final String dealId;
  final String gameId;
  final String title;
  final String storeName;
  final double salePriceUsd;
  final double normalPriceUsd;
  final int savingsPercent;
  final String? thumbUrl;
  final String dealUrl;
  final bool isDlc;
  final bool isBundle;

  const DlcOrBundleDeal({
    required this.dealId,
    required this.gameId,
    required this.title,
    required this.storeName,
    required this.salePriceUsd,
    required this.normalPriceUsd,
    required this.savingsPercent,
    this.thumbUrl,
    required this.dealUrl,
    this.isDlc = false,
    this.isBundle = false,
  });
}

class TrendingService {
  TrendingService._();
  static final TrendingService instance = TrendingService._();

  static const Set<String> _gamePassKeywords = {
    'halo',
    'forza',
    'starfield',
    'minecraft',
    'doom',
    'fallout',
    'skyrim',
    'sea of thieves',
    'age of empires',
    'gears',
    'palworld',
    'lies of p',
    'hollow knight',
    'stardew valley',
    'dead cells',
    'no man\'s sky',
    'persona',
    'diablo',
    'call of duty',
    'ea sports',
    'mass effect',
    'it takes two',
    'psychonauts',
    'ori and the',
    'hi-fi rush',
  };

  static const Set<String> _primeGamingKeywords = {
    'fallout',
    'tomb raider',
    'bioshock',
    'mafia',
    'borderlands',
    'dishonored',
    'chivalry',
    'ghostwire',
    'middle-earth',
    'batman',
    'lego',
  };

  /// Returns 'Game Pass', 'Prime Gaming', or null for subscription radar badges.
  static String? detectSubscriptionBadge(String title) {
    final lower = title.toLowerCase();
    for (final k in _gamePassKeywords) {
      if (lower.contains(k)) return 'PC Game Pass';
    }
    for (final k in _primeGamingKeywords) {
      if (lower.contains(k)) return 'Prime Radar';
    }
    return null;
  }

  /// Fetches live Steam Top Sellers, New & Trending, and Popular F2P giveaways.
  Future<List<TrendingGame>> fetchTrendingNow({String countryCode = 'IN'}) async {
    final results = <TrendingGame>[];
    final seen = <String>{};

    try {
      final resp = await http
          .get(
            Uri.parse(
                'https://store.steampowered.com/api/featuredcategories?cc=$countryCode&l=english'),
            headers: const {'Accept': 'application/json'},
          )
          .timeout(const Duration(seconds: 10));

      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body) as Map<String, dynamic>;

        void parseBucket(String key, String label) {
          final items = (data[key]?['items'] as List<dynamic>?) ?? const [];
          for (final raw in items.take(10)) {
            final item = raw as Map<String, dynamic>;
            final id = item['id']?.toString() ?? '';
            final name = (item['name'] as String?) ?? '';
            if (id.isEmpty || name.isEmpty || seen.contains(id)) continue;
            seen.add(id);

            final finalPrice = (item['final_price'] as int?) ?? 0;
            final discount = (item['discount_percent'] as int?) ?? 0;
            final currency = (item['currency'] as String?) ?? 'INR';
            final sym = currency == 'INR'
                ? '₹'
                : currency == 'EUR'
                    ? '€'
                    : currency == 'GBP'
                        ? '£'
                        : '\$';
            final priceStr = finalPrice <= 0
                ? 'Free to Play'
                : '$sym${(finalPrice / 100).toStringAsFixed(currency == 'INR' ? 0 : 2)}';

            results.add(
              TrendingGame(
                id: id,
                title: name,
                category: label,
                priceLabel: priceStr,
                discountPercent: discount,
                imageUrl: (item['header_image'] as String?) ??
                    (item['large_capsule_image'] as String?),
                storeUrl: 'https://store.steampowered.com/app/$id/',
                platform: StorePlatform.steam,
              ),
            );
          }
        }

        parseBucket('top_sellers', 'Top Seller');
        parseBucket('new_releases', 'New & Trending');
        parseBucket('specials', 'Hot Special');
      }
    } catch (_) {}

    // Also pull top popular PC F2P / giveaways from GamerPower
    try {
      final gpResp = await http
          .get(
            Uri.parse(
                'https://www.gamerpower.com/api/giveaways?platform=pc&sort-by=popularity'),
            headers: const {'Accept': 'application/json'},
          )
          .timeout(const Duration(seconds: 8));
      if (gpResp.statusCode == 200) {
        final list = jsonDecode(gpResp.body) as List<dynamic>;
        for (final raw in list.take(6)) {
          final item = raw as Map<String, dynamic>;
          final id = 'gp_${item['id']}';
          final title = (item['title'] as String?) ?? '';
          if (title.isEmpty || seen.contains(id)) continue;
          seen.add(id);
          results.add(
            TrendingGame(
              id: id,
              title: title,
              category: 'Trending Free',
              priceLabel: 'FREE',
              discountPercent: 100,
              imageUrl: item['image'] as String?,
              storeUrl: (item['open_giveaway_url'] as String?) ??
                  'https://www.gamerpower.com/',
              platform: StorePlatform.other,
            ),
          );
        }
      }
    } catch (_) {}

    return results;
  }

  /// Fetches discounted PC DLCs & expansions via CheapShark.
  Future<List<DlcOrBundleDeal>> fetchDlcDeals() async {
    final out = <DlcOrBundleDeal>[];
    final seen = <String>{};
    for (final query in ['DLC', 'Expansion', 'Season Pass']) {
      try {
        final resp = await http
            .get(
              Uri.parse(
                  'https://www.cheapshark.com/api/1.0/deals?storeID=1,25&onSale=1&title=${Uri.encodeQueryComponent(query)}&pageSize=12&sortBy=Savings'),
              headers: const {'Accept': 'application/json'},
            )
            .timeout(const Duration(seconds: 8));
        if (resp.statusCode != 200) continue;
        final list = jsonDecode(resp.body) as List<dynamic>;
        for (final raw in list) {
          final item = raw as Map<String, dynamic>;
          final dealId = (item['dealID'] as String?) ?? '';
          if (dealId.isEmpty || seen.contains(dealId)) continue;
          seen.add(dealId);
          final savings =
              double.tryParse((item['savings'] as String?) ?? '0') ?? 0;
          if (savings < 40) continue;
          final storeId = (item['storeID'] as String?) ?? '1';
          out.add(
            DlcOrBundleDeal(
              dealId: dealId,
              gameId: (item['gameID'] as String?) ?? dealId,
              title: (item['title'] as String?) ?? 'DLC Deal',
              storeName: storeId == '25' ? 'Epic Games' : 'Steam',
              salePriceUsd:
                  double.tryParse((item['salePrice'] as String?) ?? '0') ?? 0,
              normalPriceUsd:
                  double.tryParse((item['normalPrice'] as String?) ?? '0') ?? 0,
              savingsPercent: savings.round(),
              thumbUrl: item['thumb'] as String?,
              dealUrl: 'https://www.cheapshark.com/redirect?dealID=$dealId',
              isDlc: true,
            ),
          );
        }
      } catch (_) {}
    }
    out.sort((a, b) => b.savingsPercent.compareTo(a.savingsPercent));
    return out.take(24).toList();
  }

  /// Fetches PC game bundles & multi-pack deals (Humble, Fanatical, GMG, IndieGala).
  Future<List<DlcOrBundleDeal>> fetchBundleDeals() async {
    final out = <DlcOrBundleDeal>[];
    final seen = <String>{};
    const storeNames = {
      '11': 'Humble Store',
      '15': 'Fanatical',
      '3': 'GreenManGaming',
      '21': 'WinGameStore',
      '1': 'Steam Bundle',
    };
    try {
      final resp = await http
          .get(
            Uri.parse(
                'https://www.cheapshark.com/api/1.0/deals?storeID=11,15,3,1&onSale=1&title=Bundle&pageSize=20&sortBy=Savings'),
            headers: const {'Accept': 'application/json'},
          )
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode == 200) {
        final list = jsonDecode(resp.body) as List<dynamic>;
        for (final raw in list) {
          final item = raw as Map<String, dynamic>;
          final dealId = (item['dealID'] as String?) ?? '';
          if (dealId.isEmpty || seen.contains(dealId)) continue;
          seen.add(dealId);
          final savings =
              double.tryParse((item['savings'] as String?) ?? '0') ?? 0;
          if (savings < 50) continue;
          final storeId = (item['storeID'] as String?) ?? '15';
          out.add(
            DlcOrBundleDeal(
              dealId: dealId,
              gameId: (item['gameID'] as String?) ?? dealId,
              title: (item['title'] as String?) ?? 'PC Bundle',
              storeName: storeNames[storeId] ?? 'PC Bundle',
              salePriceUsd:
                  double.tryParse((item['salePrice'] as String?) ?? '0') ?? 0,
              normalPriceUsd:
                  double.tryParse((item['normalPrice'] as String?) ?? '0') ?? 0,
              savingsPercent: savings.round(),
              thumbUrl: item['thumb'] as String?,
              dealUrl: 'https://www.cheapshark.com/redirect?dealID=$dealId',
              isBundle: true,
            ),
          );
        }
      }
    } catch (_) {}
    return out;
  }
}
