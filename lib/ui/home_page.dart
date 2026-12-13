import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../models/free_game.dart';
import '../services/background_service.dart';
import '../services/database_service.dart';
import '../services/discovery_service.dart';
import '../services/notification_service.dart';
import 'webview_claimer_page.dart';

enum _StoreFilter { all, steam, epic, gog, saved }

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _discovery = DiscoveryService();
  final _searchCtrl = TextEditingController();
  final _heroCtrl = PageController(viewportFraction: 0.92);

  List<FreeGame> _games = const [];
  int _tabIndex = 0;
  int _heroPage = 0;
  _StoreFilter _storeFilter = _StoreFilter.all;
  String _searchQuery = '';
  bool _loading = false;
  String _countryCode = 'IN';
  int _syncHours = 6;
  bool _includeExtraStores = true;

  @override
  void initState() {
    super.initState();
    _initData();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _heroCtrl.dispose();
    super.dispose();
  }

  Future<void> _initData() async {
    final country =
        await DatabaseService.instance.getSetting('epic_country', 'IN');
    final hoursStr =
        await DatabaseService.instance.getSetting('sync_hours', '6');
    final extra =
        await DatabaseService.instance.getSetting('extra_stores', '1') == '1';
    if (mounted) {
      setState(() {
        _countryCode = country;
        _syncHours = int.tryParse(hoursStr) ?? 6;
        _includeExtraStores = extra;
      });
    }
    await _loadFromDb();
    await _refreshOffers();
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
      final discovered = await _discovery.discoverAllFreeGames(
        countryCode: _countryCode,
        includeExtraStores: _includeExtraStores,
      );
      final newlyAdded =
          await DatabaseService.instance.upsertDiscoveredGames(discovered);
      await NotificationService.instance.notifyNewGames(newlyAdded);
      await _loadFromDb();

      if (mounted && newlyAdded.isNotEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            content: Text('Found ${newlyAdded.length} new free game(s)!'),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            content: Text('Sync failed: $e'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openClaimer(FreeGame game, {String? queueProgress}) async {
    final result = await Navigator.of(context).push<ClaimStatus>(
      MaterialPageRoute(
        builder: (_) => WebViewClaimerPage(
          title: game.title,
          initialUrl: game.storeUrl,
          platform: game.platform,
          autoClaimMode: !game.isUpcoming,
          queueProgress: queueProgress,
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

  Future<void> _toggleBookmark(FreeGame game) async {
    await DatabaseService.instance.toggleBookmark(
      platform: game.platform,
      externalId: game.externalId,
      isBookmarked: !game.isBookmarked,
    );
    await _loadFromDb();
  }

  Future<void> _shareGame(FreeGame game) async {
    final priceNote = game.originalPrice != null ? ' (was ${game.originalPrice})' : '';
    final text = 'Free on ${game.platform.label}: ${game.title}$priceNote — ${game.storeUrl}';
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text('Copied free-game link to clipboard!'),
        ),
      );
    }
  }

  Future<void> _claimAllPending() async {
    final pending = _games
        .where((g) => !g.isUpcoming && g.status != ClaimStatus.claimed)
        .toList();
    if (pending.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text('All currently free games are already claimed!'),
        ),
      );
      return;
    }

    for (var i = 0; i < pending.length; i++) {
      if (!mounted) break;
      await _openClaimer(
        pending[i],
        queueProgress: 'Claim Queue • ${i + 1} of ${pending.length}',
      );
    }
  }

  Future<void> _openAccountLogin(StorePlatform platform) async {
    final url = switch (platform) {
      StorePlatform.steam => 'https://store.steampowered.com/login/',
      StorePlatform.epic => 'https://www.epicgames.com/id/login',
      StorePlatform.gog => 'https://www.gog.com/account',
      StorePlatform.other => 'https://www.gamerpower.com/',
    };

    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => WebViewClaimerPage(
          title: '${platform.label} Sign In',
          initialUrl: url,
          platform: platform,
          autoClaimMode: false,
        ),
      ),
    );
  }

  void _showGameDetails(FreeGame game) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF141923),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        final isClaimed = game.status == ClaimStatus.claimed;
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              if (game.imageUrl != null)
                ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: AspectRatio(
                    aspectRatio: 16 / 9,
                    child: Image.network(
                      game.imageUrl!,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => const ColoredBox(
                        color: Color(0xFF1E2636),
                        child: Icon(Icons.videogame_asset_rounded, size: 48),
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  _PlatformBadge(platform: game.platform),
                  if (game.originalPrice != null)
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: const Color(0xFF22C55E).withOpacity(0.16),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        '${game.originalPrice} → FREE',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF4ADE80),
                        ),
                      ),
                    ),
                  if (game.isExpiringSoon)
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEF4444).withOpacity(0.18),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: const Text(
                        'EXPIRING SOON',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFFF87171),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                game.title,
                style:
                    const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              Text(
                game.description.isNotEmpty
                    ? game.description
                    : 'Limited-time 100% off giveaway.',
                style: const TextStyle(
                  fontSize: 13.5,
                  color: Color(0xFF94A3B8),
                  height: 1.4,
                ),
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        _openClaimer(game);
                      },
                      icon: Icon(game.isUpcoming
                          ? Icons.open_in_browser_rounded
                          : Icons.flash_on_rounded),
                      label: Text(
                        game.isUpcoming
                            ? 'Preview Store'
                            : isClaimed
                                ? 'Open Store'
                                : 'Claim Now',
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filledTonal(
                    tooltip: 'Share Link',
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      _shareGame(game);
                    },
                    icon: const Icon(Icons.share_rounded),
                  ),
                  if (!game.isUpcoming) ...[
                    const SizedBox(width: 8),
                    IconButton.filledTonal(
                      tooltip:
                          isClaimed ? 'Mark as Pending' : 'Mark as Claimed',
                      onPressed: () async {
                        Navigator.of(ctx).pop();
                        await DatabaseService.instance.updateClaimStatus(
                          platform: game.platform,
                          externalId: game.externalId,
                          status: isClaimed
                              ? ClaimStatus.pending
                              : ClaimStatus.claimed,
                        );
                        await _loadFromDb();
                      },
                      icon: Icon(isClaimed
                          ? Icons.undo_rounded
                          : Icons.check_rounded),
                    ),
                  ],
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  List<FreeGame> _applyFilters(List<FreeGame> source) {
    return source.where((g) {
      switch (_storeFilter) {
        case _StoreFilter.all:
          break;
        case _StoreFilter.steam:
          if (g.platform != StorePlatform.steam) return false;
        case _StoreFilter.epic:
          if (g.platform != StorePlatform.epic) return false;
        case _StoreFilter.gog:
          if (g.platform != StorePlatform.gog && g.platform != StorePlatform.other) {
            return false;
          }
        case _StoreFilter.saved:
          if (!g.isBookmarked) return false;
      }
      if (_searchQuery.isNotEmpty &&
          !g.title.toLowerCase().contains(_searchQuery.toLowerCase())) {
        return false;
      }
      return true;
    }).toList();
  }

  String _formatSavedTotal(List<FreeGame> claimed) {
    var total = 0.0;
    String symbol = _countryCode == 'IN' ? '₹' : '\$';
    for (final g in claimed) {
      total += g.estimatedNumericPrice;
      if (g.originalPrice != null) {
        if (g.originalPrice!.contains('₹')) symbol = '₹';
        if (g.originalPrice!.contains('\$')) symbol = '\$';
        if (g.originalPrice!.contains('£')) symbol = '£';
        if (g.originalPrice!.contains('€')) symbol = '€';
      }
    }
    if (total <= 0) return '$symbol' '0';
    return '$symbol${NumberFormat('#,##0').format(total.round())}';
  }

  @override
  Widget build(BuildContext context) {
    final activeNow = _games.where((g) => !g.isUpcoming).toList();
    final pendingCount =
        activeNow.where((g) => g.status != ClaimStatus.claimed).length;
    final claimedList =
        activeNow.where((g) => g.status == ClaimStatus.claimed).toList();
    final upcomingCount = _games.where((g) => g.isUpcoming).length;

    return Scaffold(
      backgroundColor: const Color(0xFF0B0E14),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0B0E14),
        surfaceTintColor: Colors.transparent,
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(7),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF38BDF8), Color(0xFFA855F7)],
                ),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(Icons.bolt_rounded,
                  size: 18, color: Colors.black),
            ),
            const SizedBox(width: 10),
            const Text(
              'LootDrop',
              style: TextStyle(fontWeight: FontWeight.w800, letterSpacing: 0.3),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Sync Stores',
            onPressed: _loading ? null : _refreshOffers,
            icon: _loading
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.sync_rounded),
          ),
        ],
      ),
      body: IndexedStack(
        index: _tabIndex,
        children: [
          _buildDiscoverTab(pendingCount, claimedList, upcomingCount),
          _buildLibraryTab(claimedList),
          _buildSettingsTab(),
        ],
      ),
      floatingActionButton: _tabIndex == 0 && pendingCount > 0
          ? FloatingActionButton.extended(
              onPressed: _claimAllPending,
              backgroundColor: const Color(0xFF38BDF8),
              foregroundColor: Colors.black,
              icon: const Icon(Icons.rocket_launch_rounded),
              label: Text(
                'Claim All ($pendingCount)',
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            )
          : null,
      bottomNavigationBar: NavigationBar(
        backgroundColor: const Color(0xFF111622),
        indicatorColor: const Color(0xFF38BDF8).withOpacity(0.18),
        selectedIndex: _tabIndex,
        onDestinationSelected: (i) => setState(() => _tabIndex = i),
        destinations: [
          NavigationDestination(
            icon: Badge(
              isLabelVisible: pendingCount > 0,
              label: Text('$pendingCount'),
              child: const Icon(Icons.explore_outlined),
            ),
            selectedIcon: const Icon(Icons.explore_rounded),
            label: 'Discover',
          ),
          const NavigationDestination(
            icon: Icon(Icons.collections_bookmark_outlined),
            selectedIcon: Icon(Icons.collections_bookmark_rounded),
            label: 'Vault',
          ),
          const NavigationDestination(
            icon: Icon(Icons.tune_outlined),
            selectedIcon: Icon(Icons.tune_rounded),
            label: 'Accounts',
          ),
        ],
      ),
    );
  }

  Widget _buildDiscoverTab(
    int pending,
    List<FreeGame> claimedList,
    int upcoming,
  ) {
    final freeNow =
        _applyFilters(_games.where((g) => !g.isUpcoming).toList());
    final comingSoon =
        _applyFilters(_games.where((g) => g.isUpcoming).toList());
    final featured = _games
        .where((g) => !g.isUpcoming && g.status != ClaimStatus.claimed && g.imageUrl != null)
        .take(5)
        .toList();

    return RefreshIndicator(
      onRefresh: _refreshOffers,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(0, 6, 0, 96),
        children: [
          // Featured Hero Carousel
          if (featured.isNotEmpty && _searchQuery.isEmpty && _storeFilter == _StoreFilter.all) ...[
            SizedBox(
              height: 205,
              child: PageView.builder(
                controller: _heroCtrl,
                itemCount: featured.length,
                onPageChanged: (i) => setState(() => _heroPage = i),
                itemBuilder: (_, idx) {
                  final game = featured[idx];
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: _HeroSpotlightCard(
                      game: game,
                      onClaim: () => _openClaimer(game),
                      onTap: () => _showGameDetails(game),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(
                featured.length,
                (i) => AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  width: _heroPage == i ? 18 : 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: _heroPage == i
                        ? const Color(0xFF38BDF8)
                        : Colors.white24,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 14),
          ],

          // Stats Strip
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Expanded(
                  child: _StatTile(
                    label: 'Free Now',
                    value: '$pending',
                    color: const Color(0xFF38BDF8),
                    icon: Icons.local_fire_department_rounded,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _StatTile(
                    label: 'Saved Value',
                    value: _formatSavedTotal(claimedList),
                    color: const Color(0xFF4ADE80),
                    icon: Icons.savings_rounded,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _StatTile(
                    label: 'Upcoming',
                    value: '$upcoming',
                    color: const Color(0xFFA855F7),
                    icon: Icons.schedule_rounded,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // Search + Store Chips
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              controller: _searchCtrl,
              onChanged: (v) => setState(() => _searchQuery = v.trim()),
              decoration: InputDecoration(
                hintText: 'Search Steam, Epic, GOG giveaways...',
                prefixIcon: const Icon(Icons.search_rounded, size: 20),
                suffixIcon: _searchQuery.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.close_rounded, size: 18),
                        onPressed: () {
                          _searchCtrl.clear();
                          setState(() => _searchQuery = '');
                        },
                      )
                    : null,
                filled: true,
                fillColor: const Color(0xFF141923),
                contentPadding: const EdgeInsets.symmetric(vertical: 10),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: const BorderSide(color: Color(0xFF1F2735)),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: const BorderSide(color: Color(0xFF1F2735)),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: _StoreFilter.values.map((f) {
                final label = switch (f) {
                  _StoreFilter.all => 'All Stores',
                  _StoreFilter.steam => 'Steam',
                  _StoreFilter.epic => 'Epic Games',
                  _StoreFilter.gog => 'GOG & More',
                  _StoreFilter.saved => 'Bookmarked',
                };
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(label),
                    selected: _storeFilter == f,
                    onSelected: (_) => setState(() => _storeFilter = f),
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 16),

          // Active Free Games
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const _SectionHeader(
                  title: 'Free Right Now',
                  subtitle: 'Tap any game for details, bookmark, or claim directly',
                ),
                const SizedBox(height: 10),
                if (freeNow.isEmpty)
                  const _EmptyStateCard(
                    message:
                        'No active 100%-off drops match right now.\nPull down to refresh Steam, Epic & GOG.',
                  )
                else
                  ...freeNow.map(
                    (g) => _PremiumGameCard(
                      game: g,
                      onTap: () => _showGameDetails(g),
                      onClaim: () => _openClaimer(g),
                      onBookmark: () => _toggleBookmark(g),
                      onShare: () => _shareGame(g),
                    ),
                  ),
                if (comingSoon.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  const _SectionHeader(
                    title: 'Coming Next Week',
                    subtitle: 'Bookmark upcoming Epic drops so you remember to claim',
                  ),
                  const SizedBox(height: 10),
                  ...comingSoon.map(
                    (g) => _PremiumGameCard(
                      game: g,
                      onTap: () => _showGameDetails(g),
                      onClaim: () => _openClaimer(g),
                      onBookmark: () => _toggleBookmark(g),
                      onShare: () => _shareGame(g),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLibraryTab(List<FreeGame> claimed) {
    final savedTotal = _formatSavedTotal(claimed);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF172033), Color(0xFF1E1636)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFF28354E)),
          ),
          child: Row(
            children: [
              const Icon(Icons.emoji_events_rounded,
                  size: 38, color: Color(0xFFF59E0B)),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${claimed.length} Claimed • $savedTotal Saved',
                      style: const TextStyle(
                        fontSize: 17.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 3),
                    const Text(
                      'Stored locally in SQLite so claimed titles are never duplicated.',
                      style: TextStyle(fontSize: 12.5, color: Color(0xFF94A3B8)),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (claimed.isEmpty)
          const _EmptyStateCard(
            message:
                'Your Vault is empty.\nClaim any free game from Discover to start tracking savings.',
          )
        else
          ...claimed.map(
            (g) => _PremiumGameCard(
              game: g,
              onTap: () => _showGameDetails(g),
              onClaim: () => _openClaimer(g),
              onBookmark: () => _toggleBookmark(g),
              onShare: () => _shareGame(g),
            ),
          ),
      ],
    );
  }

  Widget _buildSettingsTab() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        const _SectionHeader(
          title: 'Store Sessions',
          subtitle: 'Sign in once to keep persistent WebView cookies',
        ),
        const SizedBox(height: 10),
        _AccountTile(
          platform: StorePlatform.steam,
          subtitle: 'One-click Add to Account on Steam',
          onTap: () => _openAccountLogin(StorePlatform.steam),
        ),
        const SizedBox(height: 8),
        _AccountTile(
          platform: StorePlatform.epic,
          subtitle: 'Weekly Epic Games Store free checkout',
          onTap: () => _openAccountLogin(StorePlatform.epic),
        ),
        const SizedBox(height: 8),
        _AccountTile(
          platform: StorePlatform.gog,
          subtitle: 'DRM-free GOG giveaway claims',
          onTap: () => _openAccountLogin(StorePlatform.gog),
        ),
        const SizedBox(height: 22),
        const _SectionHeader(
          title: 'Preferences & Tools',
          subtitle: 'Customize sources, region, and alerts',
        ),
        const SizedBox(height: 10),
        Card(
          color: const Color(0xFF141923),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: Color(0xFF1F2735)),
          ),
          child: Column(
            children: [
              SwitchListTile(
                secondary: const Icon(Icons.auto_awesome_rounded),
                title: const Text('Include GOG & Extra Giveaways'),
                subtitle: const Text('Adds GamerPower live feed alongside Steam & Epic'),
                value: _includeExtraStores,
                onChanged: (val) async {
                  setState(() => _includeExtraStores = val);
                  await DatabaseService.instance
                      .setSetting('extra_stores', val ? '1' : '0');
                  await _refreshOffers();
                },
              ),
              const Divider(height: 1, color: Color(0xFF1F2735)),
              ListTile(
                leading: const Icon(Icons.public_rounded),
                title: const Text('Epic Store Region'),
                subtitle: const Text('Controls currency shown on original prices'),
                trailing: DropdownButton<String>(
                  value: _countryCode,
                  underline: const SizedBox.shrink(),
                  items: const [
                    DropdownMenuItem(value: 'IN', child: Text('India (IN)')),
                    DropdownMenuItem(value: 'US', child: Text('United States (US)')),
                    DropdownMenuItem(value: 'GB', child: Text('United Kingdom (GB)')),
                    DropdownMenuItem(value: 'DE', child: Text('Germany (DE)')),
                  ],
                  onChanged: (val) async {
                    if (val == null) return;
                    setState(() => _countryCode = val);
                    await DatabaseService.instance
                        .setSetting('epic_country', val);
                    await _refreshOffers();
                  },
                ),
              ),
              const Divider(height: 1, color: Color(0xFF1F2735)),
              ListTile(
                leading: const Icon(Icons.update_rounded),
                title: const Text('Auto-Sync Interval'),
                subtitle: const Text('How often to check while app is active'),
                trailing: DropdownButton<int>(
                  value: _syncHours,
                  underline: const SizedBox.shrink(),
                  items: const [
                    DropdownMenuItem(value: 3, child: Text('Every 3h')),
                    DropdownMenuItem(value: 6, child: Text('Every 6h')),
                    DropdownMenuItem(value: 12, child: Text('Every 12h')),
                    DropdownMenuItem(value: 24, child: Text('Every 24h')),
                  ],
                  onChanged: (val) async {
                    if (val == null) return;
                    setState(() => _syncHours = val);
                    await DatabaseService.instance
                        .setSetting('sync_hours', '$val');
                    await BackgroundService.instance.reschedule(hours: val);
                  },
                ),
              ),
              const Divider(height: 1, color: Color(0xFF1F2735)),
              ListTile(
                leading: const Icon(Icons.notifications_active_outlined),
                title: const Text('Test Alert Notification'),
                subtitle: const Text('Verify Android notifications are enabled'),
                trailing: FilledButton.tonal(
                  onPressed: () =>
                      NotificationService.instance.sendTestNotification(),
                  child: const Text('Test'),
                ),
              ),
              const Divider(height: 1, color: Color(0xFF1F2735)),
              ListTile(
                leading: const Icon(Icons.delete_outline_rounded,
                    color: Color(0xFFF87171)),
                title: const Text('Reset Local Cache'),
                subtitle: const Text('Clears local database and re-syncs fresh offers'),
                onTap: () async {
                  await DatabaseService.instance.clearAllGames();
                  await _refreshOffers();
                },
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _HeroSpotlightCard extends StatelessWidget {
  final FreeGame game;
  final VoidCallback onTap;
  final VoidCallback onClaim;

  const _HeroSpotlightCard({
    required this.game,
    required this.onTap,
    required this.onClaim,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Image.network(
              game.imageUrl!,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => const ColoredBox(
                color: Color(0xFF1B2230),
                child: Icon(Icons.videogame_asset_rounded, size: 48),
              ),
            ),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withOpacity(0.15),
                    Colors.black.withOpacity(0.88),
                  ],
                ),
              ),
            ),
            Positioned(
              top: 12,
              left: 12,
              child: _PlatformBadge(platform: game.platform),
            ),
            if (game.originalPrice != null)
              Positioned(
                top: 12,
                right: 12,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.black.withOpacity(0.72),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    '${game.originalPrice} → FREE',
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF4ADE80),
                    ),
                  ),
                ),
              ),
            Positioned(
              left: 14,
              right: 14,
              bottom: 14,
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'FEATURED DROP',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.1,
                            color: Color(0xFF38BDF8),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          game.title,
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF38BDF8),
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 10),
                    ),
                    onPressed: onClaim,
                    child: const Text(
                      'Claim',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  final String label;
  final String value;
  final Color color;
  final IconData icon;

  const _StatTile({
    required this.label,
    required this.value,
    required this.color,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFF141923),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF1F2735)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(height: 6),
          Text(
            value,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          Text(
            label,
            style: const TextStyle(fontSize: 11.5, color: Color(0xFF94A3B8)),
          ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;
  final String subtitle;

  const _SectionHeader({required this.title, required this.subtitle});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 2),
        Text(
          subtitle,
          style: const TextStyle(fontSize: 12.5, color: Color(0xFF94A3B8)),
        ),
      ],
    );
  }
}

class _PlatformBadge extends StatelessWidget {
  final StorePlatform platform;

  const _PlatformBadge({required this.platform});

  @override
  Widget build(BuildContext context) {
    final color = switch (platform) {
      StorePlatform.steam => const Color(0xFF38BDF8),
      StorePlatform.epic => const Color(0xFFA855F7),
      StorePlatform.gog => const Color(0xFFEC4899),
      StorePlatform.other => const Color(0xFFF59E0B),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withOpacity(0.22),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withOpacity(0.5)),
      ),
      child: Text(
        platform.label,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}

class _PremiumGameCard extends StatelessWidget {
  final FreeGame game;
  final VoidCallback onTap;
  final VoidCallback onClaim;
  final VoidCallback onBookmark;
  final VoidCallback onShare;

  const _PremiumGameCard({
    required this.game,
    required this.onTap,
    required this.onClaim,
    required this.onBookmark,
    required this.onShare,
  });

  String _formatTiming() {
    final now = DateTime.now();
    if (game.isUpcoming && game.startsAt != null) {
      return 'Unlocks ${DateFormat.MMMd().add_jm().format(game.startsAt!)}';
    }
    if (game.expiresAt != null) {
      final diff = game.expiresAt!.difference(now);
      if (diff.inDays >= 1) {
        return '${diff.inDays}d ${diff.inHours % 24}h left';
      } else if (diff.inHours >= 1) {
        return '${diff.inHours}h left — hurry!';
      }
      return 'Ends ${DateFormat.MMMd().add_jm().format(game.expiresAt!)}';
    }
    return 'Limited-time giveaway';
  }

  @override
  Widget build(BuildContext context) {
    final isClaimed = game.status == ClaimStatus.claimed;

    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      color: const Color(0xFF141923),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
          color: game.isExpiringSoon
              ? const Color(0xFFEF4444).withOpacity(0.5)
              : isClaimed
                  ? const Color(0xFF22C55E).withOpacity(0.35)
                  : const Color(0xFF1F2735),
        ),
      ),
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Stack(
              children: [
                AspectRatio(
                  aspectRatio: 16 / 9,
                  child: game.imageUrl != null
                      ? Image.network(
                          game.imageUrl!,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => const ColoredBox(
                            color: Color(0xFF1B2230),
                            child: Icon(Icons.videogame_asset_rounded, size: 48),
                          ),
                        )
                      : const ColoredBox(
                          color: Color(0xFF1B2230),
                          child: Icon(Icons.videogame_asset_rounded, size: 48),
                        ),
                ),
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.black.withOpacity(0.15),
                          Colors.transparent,
                          const Color(0xFF141923).withOpacity(0.92),
                        ],
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: 10,
                  left: 10,
                  child: _PlatformBadge(platform: game.platform),
                ),
                Positioned(
                  top: 10,
                  right: 10,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: game.isExpiringSoon
                          ? const Color(0xFFDC2626)
                          : game.isUpcoming
                              ? const Color(0xFF6366F1)
                              : isClaimed
                                  ? const Color(0xFF16A34A)
                                  : const Color(0xFF0EA5E9),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      game.isExpiringSoon
                          ? 'EXPIRING SOON'
                          : game.isUpcoming
                              ? 'UPCOMING'
                              : game.status.label.toUpperCase(),
                      style: const TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
                if (game.originalPrice != null)
                  Positioned(
                    bottom: 10,
                    right: 12,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 9, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.black.withOpacity(0.74),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            game.originalPrice!,
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFF94A3B8),
                              decoration: TextDecoration.lineThrough,
                            ),
                          ),
                          const SizedBox(width: 6),
                          const Text(
                            'FREE',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF4ADE80),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 10, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          game.title,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Icon(
                              Icons.schedule_rounded,
                              size: 13.5,
                              color: game.isExpiringSoon
                                  ? const Color(0xFFF87171)
                                  : const Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: Text(
                                _formatTiming(),
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: game.isExpiringSoon
                                      ? const Color(0xFFF87171)
                                      : const Color(0xFF94A3B8),
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Bookmark',
                    onPressed: onBookmark,
                    icon: Icon(
                      game.isBookmarked
                          ? Icons.bookmark_rounded
                          : Icons.bookmark_border_rounded,
                      color: game.isBookmarked
                          ? const Color(0xFFF59E0B)
                          : const Color(0xFF94A3B8),
                      size: 21,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Share',
                    onPressed: onShare,
                    icon: const Icon(
                      Icons.share_outlined,
                      color: Color(0xFF94A3B8),
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 4),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: game.isUpcoming
                          ? const Color(0xFF242E42)
                          : isClaimed
                              ? const Color(0xFF1F2B24)
                              : const Color(0xFF38BDF8),
                      foregroundColor: game.isUpcoming
                          ? Colors.white
                          : isClaimed
                              ? const Color(0xFF4ADE80)
                              : Colors.black,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 10),
                    ),
                    onPressed: onClaim,
                    child: Text(
                      game.isUpcoming
                          ? 'Preview'
                          : isClaimed
                              ? 'Claimed'
                              : 'Claim',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AccountTile extends StatelessWidget {
  final StorePlatform platform;
  final String subtitle;
  final VoidCallback onTap;

  const _AccountTile({
    required this.platform,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = switch (platform) {
      StorePlatform.steam => const Color(0xFF38BDF8),
      StorePlatform.epic => const Color(0xFFA855F7),
      StorePlatform.gog => const Color(0xFFEC4899),
      StorePlatform.other => const Color(0xFFF59E0B),
    };

    return Card(
      color: const Color(0xFF141923),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Color(0xFF1F2735)),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        leading: CircleAvatar(
          backgroundColor: color.withOpacity(0.16),
          child: Icon(
            platform == StorePlatform.steam
                ? Icons.sports_esports_rounded
                : Icons.storefront_rounded,
            color: color,
          ),
        ),
        title: Text(
          platform.label,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          subtitle,
          style: const TextStyle(fontSize: 12.5, color: Color(0xFF94A3B8)),
        ),
        trailing: FilledButton.tonal(
          onPressed: onTap,
          child: const Text('Sign In'),
        ),
      ),
    );
  }
}

class _EmptyStateCard extends StatelessWidget {
  final String message;

  const _EmptyStateCard({required this.message});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 34),
      decoration: BoxDecoration(
        color: const Color(0xFF141923),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFF1F2735)),
      ),
      child: Column(
        children: [
          const Icon(Icons.videogame_asset_off_outlined,
              size: 40, color: Color(0xFF64748B)),
          const SizedBox(height: 10),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Color(0xFF94A3B8), height: 1.4),
          ),
        ],
      ),
    );
  }
}
