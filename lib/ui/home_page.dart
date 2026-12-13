import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models/free_game.dart';
import '../services/background_service.dart';
import '../services/database_service.dart';
import '../services/discovery_service.dart';
import '../services/notification_service.dart';
import 'webview_claimer_page.dart';

enum _StoreFilter { all, steam, epic }

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _discovery = DiscoveryService();
  final _searchCtrl = TextEditingController();

  List<FreeGame> _games = const [];
  int _tabIndex = 0;
  _StoreFilter _storeFilter = _StoreFilter.all;
  String _searchQuery = '';
  bool _loading = false;
  String _countryCode = 'IN';
  int _syncHours = 6;

  @override
  void initState() {
    super.initState();
    _initData();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _initData() async {
    final country =
        await DatabaseService.instance.getSetting('epic_country', 'IN');
    final hoursStr =
        await DatabaseService.instance.getSetting('sync_hours', '6');
    if (mounted) {
      setState(() {
        _countryCode = country;
        _syncHours = int.tryParse(hoursStr) ?? 6;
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
      final discovered =
          await _discovery.discoverAllFreeGames(countryCode: _countryCode);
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
    final url = platform == StorePlatform.steam
        ? 'https://store.steampowered.com/login/'
        : 'https://www.epicgames.com/id/login';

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
              Row(
                children: [
                  _PlatformBadge(platform: game.platform),
                  const SizedBox(width: 8),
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
                            ? 'Preview Store Page'
                            : isClaimed
                                ? 'Open in WebView'
                                : 'Claim Now',
                      ),
                    ),
                  ),
                  if (!game.isUpcoming) ...[
                    const SizedBox(width: 10),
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
      if (_storeFilter == _StoreFilter.steam &&
          g.platform != StorePlatform.steam) {
        return false;
      }
      if (_storeFilter == _StoreFilter.epic &&
          g.platform != StorePlatform.epic) {
        return false;
      }
      if (_searchQuery.isNotEmpty &&
          !g.title.toLowerCase().contains(_searchQuery.toLowerCase())) {
        return false;
      }
      return true;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final activeNow = _games.where((g) => !g.isUpcoming).toList();
    final pendingCount =
        activeNow.where((g) => g.status != ClaimStatus.claimed).length;
    final claimedCount =
        activeNow.where((g) => g.status == ClaimStatus.claimed).length;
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
          _buildDiscoverTab(pendingCount, claimedCount, upcomingCount),
          _buildLibraryTab(claimedCount),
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
            label: 'Library',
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

  Widget _buildDiscoverTab(int pending, int claimed, int upcoming) {
    final freeNow =
        _applyFilters(_games.where((g) => !g.isUpcoming).toList());
    final comingSoon =
        _applyFilters(_games.where((g) => g.isUpcoming).toList());

    return RefreshIndicator(
      onRefresh: _refreshOffers,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 96),
        children: [
          // Stats header strip
          Row(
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
                  label: 'Claimed',
                  value: '$claimed',
                  color: const Color(0xFF4ADE80),
                  icon: Icons.verified_rounded,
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
          const SizedBox(height: 14),
          // Search + store filter
          TextField(
            controller: _searchCtrl,
            onChanged: (v) => setState(() => _searchQuery = v.trim()),
            decoration: InputDecoration(
              hintText: 'Search free games...',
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
          const SizedBox(height: 10),
          Row(
            children: _StoreFilter.values.map((f) {
              final label = switch (f) {
                _StoreFilter.all => 'All Stores',
                _StoreFilter.steam => 'Steam',
                _StoreFilter.epic => 'Epic Games',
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
          const SizedBox(height: 16),
          const _SectionHeader(
            title: 'Free Right Now',
            subtitle: 'Tap any game for details or claim directly',
          ),
          const SizedBox(height: 10),
          if (freeNow.isEmpty)
            _EmptyStateCard(
              message:
                  'No active 100%-off drops match right now.\nPull down to refresh Steam & Epic.',
            )
          else
            ...freeNow.map(
              (g) => _PremiumGameCard(
                game: g,
                onTap: () => _showGameDetails(g),
                onClaim: () => _openClaimer(g),
              ),
            ),
          if (comingSoon.isNotEmpty) ...[
            const SizedBox(height: 18),
            const _SectionHeader(
              title: 'Coming Next Week',
              subtitle: 'Upcoming Epic Games Store freebies',
            ),
            const SizedBox(height: 10),
            ...comingSoon.map(
              (g) => _PremiumGameCard(
                game: g,
                onTap: () => _showGameDetails(g),
                onClaim: () => _openClaimer(g),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildLibraryTab(int claimedCount) {
    final claimed = _games
        .where((g) => g.status == ClaimStatus.claimed)
        .toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF172033), Color(0xFF1B1633)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFF28354E)),
          ),
          child: Row(
            children: [
              const Icon(Icons.emoji_events_rounded,
                  size: 36, color: Color(0xFFF59E0B)),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$claimedCount Claimed Game${claimedCount == 1 ? '' : 's'}',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    const Text(
                      'Tracked locally in SQLite so you never re-claim duplicates.',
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
                'Your claimed games will appear here.\nClaim a free game from Discover to start your vault.',
          )
        else
          ...claimed.map(
            (g) => _PremiumGameCard(
              game: g,
              onTap: () => _showGameDetails(g),
              onClaim: () => _openClaimer(g),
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
          subtitle: 'Sign in once to keep persistent cookies in WebView',
        ),
        const SizedBox(height: 10),
        _AccountTile(
          platform: StorePlatform.steam,
          subtitle: 'Required for one-click Add to Account on Steam',
          onTap: () => _openAccountLogin(StorePlatform.steam),
        ),
        const SizedBox(height: 10),
        _AccountTile(
          platform: StorePlatform.epic,
          subtitle: 'Required for Epic Games Store free checkout',
          onTap: () => _openAccountLogin(StorePlatform.epic),
        ),
        const SizedBox(height: 22),
        const _SectionHeader(
          title: 'Preferences',
          subtitle: 'Customize store region and sync frequency',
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
            ],
          ),
        ),
      ],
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
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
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
    final isSteam = platform == StorePlatform.steam;
    final color = isSteam ? const Color(0xFF38BDF8) : const Color(0xFFA855F7);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withOpacity(0.18),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withOpacity(0.45)),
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

  const _PremiumGameCard({
    required this.game,
    required this.onTap,
    required this.onClaim,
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
        return '${diff.inHours}h left';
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
          color: isClaimed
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
                      color: game.isUpcoming
                          ? const Color(0xFF6366F1)
                          : isClaimed
                              ? const Color(0xFF16A34A)
                              : const Color(0xFF0EA5E9),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      game.isUpcoming ? 'UPCOMING' : game.status.label.toUpperCase(),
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
                        color: Colors.black.withOpacity(0.72),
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
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          game.title,
                          style: const TextStyle(
                            fontSize: 16.5,
                            fontWeight: FontWeight.w700,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            const Icon(Icons.schedule_rounded,
                                size: 13.5, color: Color(0xFF94A3B8)),
                            const SizedBox(width: 4),
                            Expanded(
                              child: Text(
                                _formatTiming(),
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  color: Color(0xFF94A3B8),
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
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
                          horizontal: 16, vertical: 10),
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
    final isSteam = platform == StorePlatform.steam;
    final color = isSteam ? const Color(0xFF38BDF8) : const Color(0xFFA855F7);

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
            isSteam ? Icons.sports_esports_rounded : Icons.storefront_rounded,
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
