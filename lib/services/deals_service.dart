import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/free_game.dart';

class HotDeal {
  final String dealId;
  final String title;
  final StorePlatform platform;
  final String salePrice;
  final String normalPrice;
  final int savingsPercent;
  final String? thumbUrl;
  final String? steamRatingText;
  final String? steamRatingPercent;
  final String dealUrl;

  const HotDeal({
    required this.dealId,
    required this.title,
    required this.platform,
    required this.salePrice,
    required this.normalPrice,
    required this.savingsPercent,
    this.thumbUrl,
    this.steamRatingText,
    this.steamRatingPercent,
    required this.dealUrl,
  });
}

class DealsService {
  DealsService._();
  static final DealsService instance = DealsService._();

  /// Fetches massive 75%–95% off historical-low deals on Steam (1) & Epic (25) via CheapShark.
  Future<List<HotDeal>> fetchMegaDeals() async {
    try {
      final uri = Uri.parse(
        'https://www.cheapshark.com/api/1.0/deals?storeID=1,25&onSale=1&lowerPrice=0.01&pageSize=30&sortBy=Savings',
      );
      final resp = await http.get(uri, headers: const {'Accept': 'application/json'});
      if (resp.statusCode != 200) return [];

      final list = jsonDecode(resp.body) as List<dynamic>;
      final deals = <HotDeal>[];
      for (final raw in list) {
        final item = raw as Map<String, dynamic>;
        final savings = double.tryParse((item['savings'] as String?) ?? '0') ?? 0;
        if (savings < 75) continue;

        final storeId = (item['storeID'] as String?) ?? '1';
        final dealId = (item['dealID'] as String?) ?? '';
        final steamAppId = item['steamAppID'] as String?;

        deals.add(
          HotDeal(
            dealId: dealId,
            title: (item['title'] as String?) ?? 'Hot Deal',
            platform: storeId == '25' ? StorePlatform.epic : StorePlatform.steam,
            salePrice: '\$${item['salePrice']}',
            normalPrice: '\$${item['normalPrice']}',
            savingsPercent: savings.round(),
            thumbUrl: (steamAppId != null && steamAppId.isNotEmpty)
                ? 'https://shared.akamai.steamstatic.com/store_item_assets/steam/apps/$steamAppId/header.jpg'
                : item['thumb'] as String?,
            steamRatingText: item['steamRatingText'] as String?,
            steamRatingPercent: item['steamRatingPercent'] as String?,
            dealUrl: 'https://www.cheapshark.com/redirect?dealID=$dealId',
          ),
        );
      }
      return deals;
    } catch (_) {
      return [];
    }
  }
}
