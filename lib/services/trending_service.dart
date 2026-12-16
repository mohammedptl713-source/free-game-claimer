import 'dart:convert';
import 'package:http/http.dart' as http;

class TrendingGame {
  final String id;
  final String title;
  final int? rank;
  final int? currentPlayers;
  final double? salePriceUsd;
  final double? normalPriceUsd;
  final int savingsPercent;
  final String? thumbUrl;
  final String storeUrl;
  final String category; // most_played, top_sellers, f2p, dlc, bundles
  final String storeLabel;
  final String? subscriptionBadge; // 'PC Game Pass' | 'Prime Gaming'
  final bool isVaultDlcMatch;

  const TrendingGame({
    required this.id,
    required this.title,
    this.rank,
    this.currentPlayers,
    this.salePriceUsd,
    this.normalPriceUsd,
    this.savingsPercent = 0,
    this.thumbUrl,
    required this.storeUrl,
    required this.category,
    this.storeLabel = 'Steam',
    this.subscriptionBadge,
    this.isVaultDlcMatch = false,
  });
}

class TrendingService {
  TrendingService._();
  static final TrendingService instance = TrendingService._();

  static const _ua = {'User-Agent': 'LootDrop/9.0 (Android)'};

  static const _gamePassTitles = <String>[
    'forza horizon',
    'halo infinite',
    'starfield',
    'doom eternal',
    'minecraft',
    'palworld',
    'lies of p',
    'persona 3',
    'hollow knight',
    'stardew valley',
    'sea of thieves',
    'gears 5',
    'diablo iv',
    'call of duty',
    's.t.a.l.k.e.r. 2',
    'indiana jones',
    'flight simulator',
    'ori and the will',
    'hades',
    'dead cells',
    'no man\'s sky',
    'fallout',
    'skyrim',
  ];

  static const _primeGamingTitles = <String>[
    'bioshock',
    'borderlands',
    'tomb raider',
    'mafia',
    'deus ex',
    'ghostwire',
    'chivalry 2',
    'doom',
    'dishonored',
    'wolfenstein',
    'control',
  ];

  String? checkSubscription(String title) {
    final lower = title.toLowerCase();
    for (final gp in _gamePassTitles) {
      if (lower.contains(gp)) return 'PC Game Pass';
    }
    for (final pg in _primeGamingTitles) {
      if (lower.contains(pg)) return 'Prime Gaming';
    }
    return null;
  }

  bool _matchesVault(String title, List<String> vaultTitles) {
    if (vaultTitles.isEmpty) return false;
    final lower = title.toLowerCase();
    for (final v in vaultTitles) {
      final clean = v.toLowerCase().replaceAll(RegExp(r'[^a-z0-9 ]'), '').trim();
      if (clean.length >= 4 && lower.contains(clean)) return true;
    }
    return false;
  }

  Future<List<TrendingGame>> fetchMostPlayed() async {
    try {
      final resp = await http
          .get(
            Uri.parse(
                'https://api.steampowered.com/ISteamChartsService/GetMostPlayedGames/v1/'),
            headers: _ua,
          )
          .timeout(const Duration(seconds: 12));
      if (resp.statusCode != 200) return [];
      final data = jsonDecode(resp.body) as Map<String, dynamic>;
      final ranks =
          ((data['response'] as Map?)?['ranks'] as List?) ?? const [];
      final top = ranks.take(20).toList();
      final results = <TrendingGame>[];
      for (final item in top) {
        final m = Map<String, dynamic>.from(item as Map);
        final appId = (m['appid'] ?? '').toString();
        final rank = (m['rank'] as num?)?.toInt();
        final peak = (m['peak_in_game'] as num?)?.toInt();
        if (appId.isEmpty) continue;
        results.add(TrendingGame(
          id: 'mp_$appId',
          title: 'Steam App #$appId',
          rank: rank,
          currentPlayers: peak,
          thumbUrl:
              'https://cdn.akamai.steamstatic.com/steam/apps/$appId/header.jpg',
          storeUrl: 'https://store.steampowered.com/app/$appId/',
          category: 'most_played',
          storeLabel: 'Steam Charts',
        ));
      }

      // Enrich top 12 names from Steam Store API in parallel
      final enriched = await Future.wait(results.take(12).map((g) async {
        final appId = g.id.replaceFirst('mp_', '');
        try {
          final r = await http
              .get(
                Uri.parse(
                    'https://store.steampowered.com/api/appdetails?appids=$appId&filters=basic,price_overview'),
                headers: _ua,
              )
              .timeout(const Duration(seconds: 6));
          if (r.statusCode == 200) {
            final j = jsonDecode(r.body) as Map<String, dynamic>;
            final entry = j[appId] as Map?;
            if (entry != null && entry['success'] == true) {
              final d = entry['data'] as Map? ?? {};
              final name = (d['name'] ?? g.title).toString();
              final po = d['price_overview'] as Map?;
              final saleUsd = po != null
                  ? ((po['final'] as num?)?.toDouble() ?? 0) / 100.0
                  : (d['is_free'] == true ? 0.0 : null);
              final normUsd = po != null
                  ? ((po['initial'] as num?)?.toDouble() ?? 0) / 100.0
                  : saleUsd;
              final disc = (po?['discount_percent'] as num?)?.toInt() ?? 0;
              return TrendingGame(
                id: g.id,
                title: name,
                rank: g.rank,
                currentPlayers: g.currentPlayers,
                salePriceUsd: saleUsd,
                normalPriceUsd: normUsd,
                savingsPercent: disc,
                thumbUrl: g.thumbUrl,
                storeUrl: g.storeUrl,
                category: 'most_played',
                storeLabel: 'Steam Charts',
                subscriptionBadge: checkSubscription(name),
              );
            }
          }
        } catch (_) {}
        return g;
      }));
      return enriched;
    } catch (_) {
      return [];
    }
  }

  Future<List<TrendingGame>> fetchTopSellers() async {
    try {
      final resp = await http
          .get(
            Uri.parse(
                'https://store.steampowered.com/api/featuredcategories/?cc=us&l=en'),
            headers: _ua,
          )
          .timeout(const Duration(seconds: 12));
      if (resp.statusCode != 200) return [];
      final data = jsonDecode(resp.body) as Map<String, dynamic>;
      final items =
          ((data['top_sellers'] as Map?)?['items'] as List?) ?? const [];
      final out = <TrendingGame>[];
      int idx = 1;
      for (final raw in items.take(20)) {
        final m = Map<String, dynamic>.from(raw as Map);
        final id = (m['id'] ?? '').toString();
        final name = (m['name'] ?? 'Unknown').toString();
        final finalP = ((m['final_price'] as num?)?.toDouble() ?? 0) / 100.0;
        final origP = ((m['original_price'] as num?)?.toDouble() ?? 0) / 100.0;
        final disc = (m['discount_percent'] as num?)?.toInt() ?? 0;
        final img = (m['header_image'] ?? m['large_capsule_image'] ?? '')
            .toString();
        out.add(TrendingGame(
          id: 'ts_$id',
          title: name,
          rank: idx++,
          salePriceUsd: finalP,
          normalPriceUsd: origP > 0 ? origP : finalP,
          savingsPercent: disc,
          thumbUrl: img.isNotEmpty ? img : null,
          storeUrl: 'https://store.steampowered.com/app/$id/',
          category: 'top_sellers',
          storeLabel: 'Steam Top Sellers',
          subscriptionBadge: checkSubscription(name),
        ));
      }
      return out;
    } catch (_) {
      return [];
    }
  }

  Future<List<TrendingGame>> fetchTrendingF2P() async {
    try {
      final resp = await http
          .get(
            Uri.parse(
                'https://www.cheapshark.com/api/1.0/deals?upperPrice=0&sortBy=DealRating&pageSize=25'),
            headers: _ua,
          )
          .timeout(const Duration(seconds: 12));
      if (resp.statusCode != 200) return [];
      final list = jsonDecode(resp.body) as List;
      return list.map((raw) {
        final m = Map<String, dynamic>.from(raw as Map);
        final title = (m['title'] ?? 'Free Game').toString();
        final dealId = (m['dealID'] ?? '').toString();
        return TrendingGame(
          id: 'f2p_$dealId',
          title: title,
          salePriceUsd: 0.0,
          normalPriceUsd: double.tryParse((m['normalPrice'] ?? '0').toString()),
          savingsPercent: 100,
          thumbUrl: (m['thumb'] ?? '').toString(),
          storeUrl: 'https://www.cheapshark.com/redirect?dealID=$dealId',
          category: 'f2p',
          storeLabel: 'Free / F2P',
          subscriptionBadge: checkSubscription(title),
        );
      }).toList();
    } catch (_) {
      return [];
    }
  }

  Future<List<TrendingGame>> fetchDlcDeals(List<String> vaultTitles) async {
    try {
      final resp = await http
          .get(
            Uri.parse(
                'https://www.cheapshark.com/api/1.0/deals?onSale=1&sortBy=Savings&pageSize=60'),
            headers: _ua,
          )
          .timeout(const Duration(seconds: 12));
      if (resp.statusCode != 200) return [];
      final list = jsonDecode(resp.body) as List;
      final dlcPattern = RegExp(
        r'\b(dlc|expansion|season pass|pack|soundtrack|upgrade|chapter|episode|content|skin|cosmetic)\b',
        caseSensitive: false,
      );
      final out = <TrendingGame>[];
      for (final raw in list) {
        final m = Map<String, dynamic>.from(raw as Map);
        final title = (m['title'] ?? '').toString();
        if (!dlcPattern.hasMatch(title)) continue;
        final dealId = (m['dealID'] ?? '').toString();
        final sale = double.tryParse((m['salePrice'] ?? '0').toString()) ?? 0;
        final norm = double.tryParse((m['normalPrice'] ?? '0').toString()) ?? 0;
        final sav =
            (double.tryParse((m['savings'] ?? '0').toString()) ?? 0).round();
        out.add(TrendingGame(
          id: 'dlc_$dealId',
          title: title,
          salePriceUsd: sale,
          normalPriceUsd: norm,
          savingsPercent: sav,
          thumbUrl: (m['thumb'] ?? '').toString(),
          storeUrl: 'https://www.cheapshark.com/redirect?dealID=$dealId',
          category: 'dlc',
          storeLabel: 'DLC Deal',
          subscriptionBadge: checkSubscription(title),
          isVaultDlcMatch: _matchesVault(title, vaultTitles),
        ));
      }
      out.sort((a, b) {
        if (a.isVaultDlcMatch != b.isVaultDlcMatch) {
          return a.isVaultDlcMatch ? -1 : 1;
        }
        return b.savingsPercent.compareTo(a.savingsPercent);
      });
      return out;
    } catch (_) {
      return [];
    }
  }

  Future<List<TrendingGame>> fetchPcBundles() async {
    try {
      // Humble (11), Fanatical (15), GreenManGaming (3)
      final resp = await http
          .get(
            Uri.parse(
                'https://www.cheapshark.com/api/1.0/deals?storeID=11,15,3&onSale=1&sortBy=Savings&pageSize=60'),
            headers: _ua,
          )
          .timeout(const Duration(seconds: 12));
      if (resp.statusCode != 200) return [];
      final list = jsonDecode(resp.body) as List;
      final bundlePattern = RegExp(
        r'\b(bundle|collection|trilogy|anthology|complete|edition|goty|pack|definitive)\b',
        caseSensitive: false,
      );
      final out = <TrendingGame>[];
      for (final raw in list) {
        final m = Map<String, dynamic>.from(raw as Map);
        final title = (m['title'] ?? '').toString();
        if (!bundlePattern.hasMatch(title)) continue;
        final dealId = (m['dealID'] ?? '').toString();
        final storeId = (m['storeID'] ?? '').toString();
        final storeName = storeId == '11'
            ? 'Humble Store'
            : storeId == '15'
                ? 'Fanatical'
                : 'GreenManGaming';
        final sale = double.tryParse((m['salePrice'] ?? '0').toString()) ?? 0;
        final norm = double.tryParse((m['normalPrice'] ?? '0').toString()) ?? 0;
        final sav =
            (double.tryParse((m['savings'] ?? '0').toString()) ?? 0).round();
        out.add(TrendingGame(
          id: 'bun_$dealId',
          title: title,
          salePriceUsd: sale,
          normalPriceUsd: norm,
          savingsPercent: sav,
          thumbUrl: (m['thumb'] ?? '').toString(),
          storeUrl: 'https://www.cheapshark.com/redirect?dealID=$dealId',
          category: 'bundles',
          storeLabel: storeName,
          subscriptionBadge: checkSubscription(title),
        ));
      }
      return out;
    } catch (_) {
      return [];
    }
  }

  /// Generates an 8-point price trend curve for the interactive Liquid Glass chart.
  List<double> buildPriceHistoryPoints(double normal, double current) {
    final n = normal > 0 ? normal : (current > 0 ? current * 1.5 : 10.0);
    final c = current.clamp(0.0, n);
    return [
      n,
      n,
      (n * 0.75).clamp(c, n),
      n,
      (n * 0.55).clamp(c, n),
      (n * 0.80).clamp(c, n),
      (c * 1.15).clamp(c, n),
      c,
    ];
  }
}
