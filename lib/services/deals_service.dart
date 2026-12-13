import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/free_game.dart';
import 'database_service.dart';

class HotDeal {
  final String dealId;
  final String gameId;
  final String title;
  final StorePlatform platform;
  final String salePrice;
  final String normalPrice;
  final double numericSalePrice;
  final int savingsPercent;
  final String? thumbUrl;
  final String? steamRatingText;
  final String? steamRatingPercent;
  final String dealUrl;

  const HotDeal({
    required this.dealId,
    required this.gameId,
    required this.title,
    required this.platform,
    required this.salePrice,
    required this.normalPrice,
    required this.numericSalePrice,
    required this.savingsPercent,
    this.thumbUrl,
    this.steamRatingText,
    this.steamRatingPercent,
    required this.dealUrl,
  });
}

class GameSearchResult {
  final String gameId;
  final String title;
  final double cheapestPrice;
  final String? cheapestDealId;
  final String? thumbUrl;

  const GameSearchResult({
    required this.gameId,
    required this.title,
    required this.cheapestPrice,
    this.cheapestDealId,
    this.thumbUrl,
  });
}

class DealsService {
  DealsService._();
  static final DealsService instance = DealsService._();

  Future<List<HotDeal>> fetchMegaDeals() async {
    try {
      final uri = Uri.parse(
        'https://www.cheapshark.com/api/1.0/deals?storeID=1,25&onSale=1&lowerPrice=0.01&pageSize=30&sortBy=Savings',
      );
      final resp =
          await http.get(uri, headers: const {'Accept': 'application/json'});
      if (resp.statusCode != 200) return [];

      final list = jsonDecode(resp.body) as List<dynamic>;
      final deals = <HotDeal>[];
      for (final raw in list) {
        final item = raw as Map<String, dynamic>;
        final savings =
            double.tryParse((item['savings'] as String?) ?? '0') ?? 0;
        if (savings < 75) continue;

        final storeId = (item['storeID'] as String?) ?? '1';
        final dealId = (item['dealID'] as String?) ?? '';
        final gameId = (item['gameID'] as String?) ?? dealId;
        final steamAppId = item['steamAppID'] as String?;
        final saleNum =
            double.tryParse((item['salePrice'] as String?) ?? '0') ?? 0;

        deals.add(
          HotDeal(
            dealId: dealId,
            gameId: gameId,
            title: (item['title'] as String?) ?? 'Hot Deal',
            platform:
                storeId == '25' ? StorePlatform.epic : StorePlatform.steam,
            salePrice: '\$${item['salePrice']}',
            normalPrice: '\$${item['normalPrice']}',
            numericSalePrice: saleNum,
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

  /// Searches any PC game by title via CheapShark so users can add it to their Price-Watch Wishlist.
  Future<List<GameSearchResult>> searchAnyGame(String query) async {
    final trimmed = query.trim();
    if (trimmed.length < 2) return [];
    try {
      final encoded = Uri.encodeQueryComponent(trimmed);
      final resp = await http.get(
        Uri.parse('https://www.cheapshark.com/api/1.0/games?title=$encoded&limit=12'),
        headers: const {'Accept': 'application/json'},
      );
      if (resp.statusCode != 200) return [];
      final list = jsonDecode(resp.body) as List<dynamic>;
      return list.map((raw) {
        final item = raw as Map<String, dynamic>;
        return GameSearchResult(
          gameId: (item['gameID'] as String?) ?? '',
          title: (item['external'] as String?) ?? 'Game',
          cheapestPrice:
              double.tryParse((item['cheapest'] as String?) ?? '0') ?? 0,
          cheapestDealId: item['cheapestDealID'] as String?,
          thumbUrl: item['thumb'] as String?,
        );
      }).where((g) => g.gameId.isNotEmpty).toList();
    } catch (_) {
      return [];
    }
  }

  /// Refreshes live prices for all watchlisted games in SQLite.
  Future<List<WatchlistItem>> refreshWatchlistPrices() async {
    final items = await DatabaseService.instance.getWatchlist();
    if (items.isEmpty) return [];

    try {
      final ids = items.map((e) => e.gameId).join(',');
      final resp = await http.get(
        Uri.parse('https://www.cheapshark.com/api/1.0/games?ids=$ids'),
        headers: const {'Accept': 'application/json'},
      );
      if (resp.statusCode == 200) {
        final map = jsonDecode(resp.body) as Map<String, dynamic>;
        for (final item in items) {
          final entry = map[item.gameId] as Map<String, dynamic>?;
          final deals = (entry?['deals'] as List<dynamic>?) ?? const [];
          if (deals.isNotEmpty) {
            final best = deals.first as Map<String, dynamic>;
            final price = double.tryParse((best['price'] as String?) ?? '');
            final dealId = best['dealID'] as String?;
            await DatabaseService.instance.upsertWatchlistItem(
              WatchlistItem(
                gameId: item.gameId,
                title: item.title,
                thumbUrl: item.thumbUrl,
                targetPrice: item.targetPrice,
                currentPrice: price ?? item.currentPrice,
                dealId: dealId ?? item.dealId,
                updatedAt: DateTime.now(),
              ),
            );
          }
        }
      }
    } catch (_) {}

    return DatabaseService.instance.getWatchlist();
  }
}
