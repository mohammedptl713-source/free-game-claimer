import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models/free_game.dart';
import '../services/database_service.dart';
import '../services/discovery_service.dart';
import '../services/notification_service.dart';
import 'webview_claimer_page.dart';

enum _FilterOption { all, pending, claimed, steam, epic }

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _discovery = DiscoveryService();
  List<FreeGame> _games = const [];
  _FilterOption _filter = _FilterOption.all;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _loadFromDb().then((_) => _refreshOffers());
  }

  Future<void> _loadFromDb() async {
    final stored = await DatabaseService.instance.getAllGames();
    if (mounted) {
      setState(() => _games = stored);
    }
  }

  Future<void> _refreshOffers() async {
    setState(() => _loading = true);
    try {
      final discovered = await _discovery.discoverAllFreeGames();
      final newlyAdded = await DatabaseService.instance.upsertDiscoveredGames(discovered);
      await NotificationService.instance.notifyNewGames(newlyAdded);
      await _loadFromDb();

      if (mounted && newlyAdded.isNotEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Found ${newlyAdded.length} new free game(s)!')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Sync failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openClaimer(FreeGame game) async {
    final result = await Navigator.of(context).push<ClaimStatus>(
      MaterialPageRoute(
        builder: (_) => WebViewClaimerPage(
          title: game.title,
          initialUrl: game.storeUrl,
          platform: game.platform,
          autoClaimMode: true,
        ),
      ),
    );

    if (result != null) {
      await DatabaseService.instance.updateClaimStatus(
        platform: game.platform,
        externalId: game.externalId,
        status: result,
      );
      await _loadFromDb();
    }
  }

  Future<void> _openAccountLogin(StorePlatform platform) async {
    final url = platform == StorePlatform.steam
        ? 'https://store.steampowered.com/login/'
        : 'https://www.epicgames.com/id/login';

    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => WebViewClaimerPage(
          title: '${platform.label} Login',
          initialUrl: url,
          platform: platform,
          autoClaimMode: false,
        ),
      ),
    );
  }

  List<FreeGame> get _filteredGames {
    return switch (_filter) {
      _FilterOption.all => _games,
      _FilterOption.pending =>
        _games.where((g) => g.status != ClaimStatus.claimed).toList(),
      _FilterOption.claimed =>
        _games.where((g) => g.status == ClaimStatus.claimed).toList(),
      _FilterOption.steam =>
        _games.where((g) => g.platform == StorePlatform.steam).toList(),
      _FilterOption.epic =>
        _games.where((g) => g.platform == StorePlatform.epic).toList(),
    };
  }

  @override
  Widget build(BuildContext context) {
    final items = _filteredGames;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Free Game Claimer'),
        actions: [
          IconButton(
            tooltip: 'Sync free games',
            onPressed: _loading ? null : _refreshOffers,
            icon: _loading
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh),
          ),
          PopupMenuButton<StorePlatform>(
            tooltip: 'Store Accounts',
            icon: const Icon(Icons.account_circle_outlined),
            onSelected: _openAccountLogin,
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: StorePlatform.steam,
                child: Text('Sign in to Steam'),
              ),
              PopupMenuItem(
                value: StorePlatform.epic,
                child: Text('Sign in to Epic Games'),
              ),
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: _FilterOption.values.map((option) {
                final label = option.name[0].toUpperCase() + option.name.substring(1);
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FilterChip(
                    label: Text(label),
                    selected: _filter == option,
                    onSelected: (_) => setState(() => _filter = option),
                  ),
                );
              }).toList(),
            ),
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _refreshOffers,
              child: items.isEmpty
                  ? ListView(
                      children: const [
                        SizedBox(height: 120),
                        Center(
                          child: Text(
                            'No matching free games yet.\nPull to refresh or tap Sync.',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ],
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.all(12),
                      itemCount: items.length,
                      itemBuilder: (context, index) => _GameCard(
                        game: items[index],
                        onClaim: () => _openClaimer(items[index]),
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class _GameCard extends StatelessWidget {
  final FreeGame game;
  final VoidCallback onClaim;

  const _GameCard({required this.game, required this.onClaim});

  @override
  Widget build(BuildContext context) {
    final expiryText = game.expiresAt != null
        ? 'Ends ${DateFormat.MMMd().add_jm().format(game.expiresAt!)}'
        : 'Limited-time offer';

    final isClaimed = game.status == ClaimStatus.claimed;

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (game.imageUrl != null)
            Image.network(
              game.imageUrl!,
              width: 128,
              height: 96,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => const SizedBox(
                width: 128,
                height: 96,
                child: Icon(Icons.videogame_asset_outlined, size: 36),
              ),
            ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Chip(
                        label: Text(game.platform.label),
                        visualDensity: VisualDensity.compact,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        game.status.label,
                        style: Theme.of(context).textTheme.labelMedium,
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    game.title,
                    style: Theme.of(context).textTheme.titleMedium,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    expiryText,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton.tonal(
                      onPressed: onClaim,
                      child: Text(isClaimed ? 'Open Store Page' : 'Claim in WebView'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
