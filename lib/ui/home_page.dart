import 'dart:math';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../models/free_game.dart';
import '../services/background_service.dart';
import '../services/cloud_sync_service.dart';
import '../services/database_service.dart';
import '../services/deals_service.dart';
import '../services/discovery_service.dart';
import '../services/game_intel_service.dart';
import '../services/notification_service.dart';
import '../services/steam_sync_service.dart';
import '../services/theme_controller.dart';
import '../services/update_service.dart';
import '../services/webhook_service.dart';
import '../services/widget_bridge.dart';
import 'glass_widgets.dart';
import 'webview_claimer_page.dart';

enum _StoreFilter { all, forever, weekend, steam, epic, gog, saved }

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _discovery = DiscoveryService();
  final _searchCtrl = TextEditingController();
  final _heroCtrl = PageController(viewportFraction: 0.90);
  final _webhookCtrl = TextEditingController();
  final _steamProfileCtrl = TextEditingController();

  List<FreeGame> _games = const [];
  List<HotDeal> _deals = const [];
  List<WatchlistItem> _watchlist = const [];
  int _tabIndex = 0;
  int _heroPage = 0;
  _StoreFilter _storeFilter = _StoreFilter.all;
  String _vaultStatusFilter = 'all';
  String _searchQuery = '';
  bool _loading = false;
  bool _loadingDeals = false;
  bool _cloudBusy = false;
  bool _checkingUpdate = false;
  String _countryCode = 'IN';
  int _syncHours = 6;
  bool _includeExtraStores = true;
  int _pcRamGb = 16;
  String _pcGpuTier = 'mid';
  String _cloudUser = '';
  String _cloudLastSync = '';
  AppUpdateInfo? _availableUpdate;

  @override
  void initState() {
    super.initState();
    _initData();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _heroCtrl.dispose();
    _webhookCtrl.dispose();
    _steamProfileCtrl.dispose();
    super.dispose();
  }

  Future<void> _initData() async {
    final country = await DatabaseService.instance.getSetting('epic_country', 'IN');
    final hoursStr = await DatabaseService.instance.getSetting('sync_hours', '6');
    final extra = await DatabaseService.instance.getSetting('extra_stores', '1') == '1';
    final webhook = await DatabaseService.instance.getSetting('discord_webhook', '');
    final steamProf = await DatabaseService.instance.getSetting('steam_profile', '');
    final ramStr = await DatabaseService.instance.getSetting('pc_ram_gb', '16');
    final gpuTier = await DatabaseService.instance.getSetting('pc_gpu_tier', 'mid');
    final cUser = await CloudSyncService.instance.signedInUser;
    final cSync = await CloudSyncService.instance.lastSyncTime;

    if (mounted) {
      setState(() {
        _countryCode = country;
        _syncHours = int.tryParse(hoursStr) ?? 6;
        _includeExtraStores = extra;
        _webhookCtrl.text = webhook;
        _steamProfileCtrl.text = steamProf;
        _pcRamGb = int.tryParse(ramStr) ?? 16;
        _pcGpuTier = gpuTier;
        _cloudUser = cUser;
        _cloudLastSync = cSync;
      });
    }
    await _loadFromDb();
    await Future.wait([
      _refreshOffers(),
      _refreshDeals(),
      _checkForAppUpdate(silent: true),
    ]);
  }

  Future<void> _loadFromDb() async {
    final stored = await DatabaseService.instance.getAllGames();
    final watch = await DatabaseService.instance.getWatchlist();
    if (mounted) {
      setState(() {
        _games = stored;
        _watchlist = watch;
      });
    }
    await WidgetBridge.updateHomeWidget(stored);
  }

  Future<void> _refreshOffers() async {
    setState(() => _loading = true);
    try {
      final discovered = await _discovery.discoverAllFreeGames(
        countryCode: _countryCode,
        includeExtraStores: _includeExtraStores,
      );
      final newlyAdded = await DatabaseService.instance.upsertDiscoveredGames(discovered);
      await NotificationService.instance.notifyNewGames(newlyAdded);
      if (newlyAdded.isNotEmpty) {
        await WebhookService.instance.sendGamesToDiscord(newlyAdded);
      }
      if (_steamProfileCtrl.text.trim().isNotEmpty) {
        await SteamSyncService.instance
            .syncOwnedSteamGames(_steamProfileCtrl.text.trim())
            .catchError((_) => 0);
      }
      await _loadFromDb();

      if (mounted && newlyAdded.isNotEmpty) {
        _showToast('Found ${newlyAdded.length} new free game(s)!');
      }
    } catch (e) {
      if (mounted) _showToast('Sync failed: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _refreshDeals() async {
    setState(() => _loadingDeals = true);
    try {
      final results = await Future.wait([
        DealsService.instance.fetchMegaDeals(),
        DealsService.instance.refreshWatchlistPrices(),
      ]);
      if (mounted) {
        setState(() {
          _deals = results[0] as List<HotDeal>;
          _watchlist = results[1] as List<WatchlistItem>;
        });
      }
    } finally {
      if (mounted) setState(() => _loadingDeals = false);
    }
  }

  Future<void> _checkForAppUpdate({bool silent = false}) async {
    if (!silent) setState(() => _checkingUpdate = true);
    try {
      final info = await UpdateService.instance.checkForUpdate();
      if (!mounted) return;
      setState(() => _availableUpdate = info);
      if (!silent) {
        if (info != null) {
          _showUpdateDialog(info);
        } else {
          _showToast('You are on the latest version (v${UpdateService.currentVersion})!');
        }
      }
    } finally {
      if (mounted && !silent) setState(() => _checkingUpdate = false);
    }
  }

  void _showUpdateDialog(AppUpdateInfo info) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('LootDrop v${info.latestVersion} Available'),
        content: SingleChildScrollView(
          child: Text(
            info.releaseNotes,
            style: const TextStyle(fontSize: 13, height: 1.4),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Later'),
          ),
          FilledButton.icon(
            onPressed: () {
              Navigator.of(ctx).pop();
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => WebViewClaimerPage(
                    title: 'Download LootDrop v${info.latestVersion}',
                    initialUrl: info.downloadUrl,
                    platform: StorePlatform.other,
                    autoClaimMode: false,
                  ),
                ),
              );
            },
            icon: const Icon(Icons.download_rounded, size: 18),
            label: const Text('Download APK'),
          ),
        ],
      ),
    );
  }

  Future<void> _autoBackupIfSignedIn() async {
    if (await CloudSyncService.instance.isLoggedIn) {
      await CloudSyncService.instance.backupToCloud();
      final syncTime = await CloudSyncService.instance.lastSyncTime;
      if (mounted) setState(() => _cloudLastSync = syncTime);
    }
  }

  void _showToast(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        content: Text(msg),
      ),
    );
  }

  Future<void> _openClaimer(FreeGame game, {String? queueProgress}) async {
    HapticFeedback.lightImpact();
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
      await _autoBackupIfSignedIn();
    }
  }

  Future<void> _toggleBookmark(FreeGame game) async {
    HapticFeedback.selectionClick();
    await DatabaseService.instance.toggleBookmark(
      platform: game.platform,
      externalId: game.externalId,
      isBookmarked: !game.isBookmarked,
    );
    await _loadFromDb();
    await _autoBackupIfSignedIn();
  }

  Future<void> _shareGame(FreeGame game) async {
    HapticFeedback.selectionClick();
    final typeTag = game.isFreeWeekend ? '⏱️ Free Weekend' : '🎁 FREE TO KEEP FOREVER';
    final priceLine = game.originalPrice != null ? '\n💰 Worth: ${game.originalPrice}' : '';
    final expiryLine = game.expiresAt != null
        ? '\n⏳ Ends: ${DateFormat('MMM d, h:mm a').format(game.expiresAt!.toLocal())}'
        : '';
    final text =
        '$typeTag\n🎮 ${game.title}\n🏪 Store: ${game.platform.label}$priceLine$expiryLine\n🔗 Claim: ${game.storeUrl}\n\n— Shared via LootDrop';
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) _showToast('Copied Loot Card to clipboard!');
  }

  Future<void> _shareVaultFlex(List<FreeGame> claimed) async {
    HapticFeedback.mediumImpact();
    final saved = _formatSavedTotal(claimed);
    final streak = _computeWeeklyStreak(claimed);
    final epic = claimed.where((c) => c.platform == StorePlatform.epic).length;
    final steam = claimed.where((c) => c.platform == StorePlatform.steam).length;
    final completed =
        claimed.where((c) => c.playStatus == PlayStatus.completed).length;
    final text =
        '🏆 My LootDrop Vault\n🎮 ${claimed.length} Free Games Claimed\n💰 Total Value Saved: $saved\n🔥 Claim Streak: $streak week${streak == 1 ? '' : 's'}\n📊 Epic: $epic • Steam: $steam • Completed: $completed\n\n— Tracked with LootDrop';
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) _showToast('Copied Vault Flex Card to clipboard!');
  }

  String _buildGoogleCalendarUrl(FreeGame game) {
    final targetTime = (game.isUpcoming ? game.startsAt : game.expiresAt) ??
        DateTime.now().add(const Duration(hours: 2));
    final utcStart = targetTime.toUtc();
    final utcEnd = utcStart.add(const Duration(hours: 1));
    String fmt(DateTime dt) =>
        '${dt.year.toString().padLeft(4, '0')}${dt.month.toString().padLeft(2, '0')}${dt.day.toString().padLeft(2, '0')}T${dt.hour.toString().padLeft(2, '0')}${dt.minute.toString().padLeft(2, '0')}00Z';
    final title = Uri.encodeQueryComponent(
      game.isUpcoming
          ? 'LootDrop Unlock: ${game.title}'
          : 'Last Chance Free: ${game.title}',
    );
    final details = Uri.encodeQueryComponent(
      'Claim ${game.title} on ${game.platform.label}: ${game.storeUrl}',
    );
    return 'https://calendar.google.com/calendar/render?action=TEMPLATE&text=$title&dates=${fmt(utcStart)}/${fmt(utcEnd)}&details=$details';
  }

  Future<void> _showDropCalendarSheet() async {
    HapticFeedback.selectionClick();
    final dated = _games
        .where((g) =>
            (g.isUpcoming && g.startsAt != null) ||
            (!g.isUpcoming &&
                g.status != ClaimStatus.claimed &&
                g.expiresAt != null))
        .toList()
      ..sort((a, b) {
        final ta = (a.isUpcoming ? a.startsAt : a.expiresAt) ?? DateTime(2099);
        final tb = (b.isUpcoming ? b.startsAt : b.expiresAt) ?? DateTime(2099);
        return ta.compareTo(tb);
      });

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final g = GlassColors(Theme.of(ctx).brightness == Brightness.dark);
        return DraggableScrollableSheet(
          initialChildSize: 0.72,
          minChildSize: 0.45,
          maxChildSize: 0.92,
          expand: false,
          builder: (_, scrollCtrl) => GlassContainer(
            borderRadius: 28,
            blur: 26,
            strong: true,
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 20),
            child: ListView(
              controller: scrollCtrl,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: g.textSecondary.withOpacity(0.35),
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Icon(Icons.calendar_month_rounded, color: g.accent),
                    const SizedBox(width: 8),
                    Text(
                      'Free Drop Calendar',
                      style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                        color: g.textPrimary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  'Expiring active drops & upcoming unlocks in your local time',
                  style: TextStyle(fontSize: 12.5, color: g.textSecondary),
                ),
                const SizedBox(height: 14),
                if (dated.isEmpty)
                  const _EmptyStateCard(
                    message:
                        'No dated expirations or upcoming drops found yet.\nPull to refresh stores first.',
                  )
                else
                  ...dated.map((game) {
                    final dt = (game.isUpcoming ? game.startsAt : game.expiresAt)!
                        .toLocal();
                    final label = game.isUpcoming ? 'Unlocks' : 'Expires';
                    final badgeColor = game.isUpcoming
                        ? const Color(0xFF0EA5E9)
                        : (game.isExpiringSoon
                            ? const Color(0xFFEF4444)
                            : const Color(0xFFF59E0B));
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: GlassContainer(
                        borderRadius: 16,
                        padding: const EdgeInsets.all(12),
                        borderColor: badgeColor.withOpacity(0.45),
                        child: Row(
                          children: [
                            Container(
                              width: 50,
                              padding: const EdgeInsets.symmetric(vertical: 6),
                              decoration: BoxDecoration(
                                color: badgeColor.withOpacity(0.16),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Column(
                                children: [
                                  Text(
                                    DateFormat('MMM').format(dt).toUpperCase(),
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w800,
                                      color: badgeColor,
                                    ),
                                  ),
                                  Text(
                                    DateFormat('d').format(dt),
                                    style: TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.w900,
                                      color: g.textPrimary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    game.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      color: g.textPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '$label ${DateFormat('EEE, h:mm a').format(dt)} • ${game.platform.label}',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: g.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: 'Add to Google Calendar',
                              icon: Icon(Icons.event_available_rounded,
                                  color: g.accent),
                              onPressed: () {
                                Navigator.of(ctx).pop();
                                Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => WebViewClaimerPage(
                                      title: 'Add Drop Reminder',
                                      initialUrl: _buildGoogleCalendarUrl(game),
                                      platform: StorePlatform.other,
                                      autoClaimMode: false,
                                    ),
                                  ),
                                );
                              },
                            ),
                          ],
                        ),
                      ),
                    );
                  }),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _showHistoricalLowDialog(HotDeal deal) async {
    HapticFeedback.selectionClick();
    showDialog<void>(
      context: context,
      builder: (ctx) {
        final g = GlassColors(Theme.of(ctx).brightness == Brightness.dark);
        return AlertDialog(
          title: Text(deal.title, maxLines: 2, overflow: TextOverflow.ellipsis),
          content: FutureBuilder<HistoricalLowInfo?>(
            future: DealsService.instance.fetchHistoricalLow(deal.gameId),
            builder: (_, snap) {
              if (snap.connectionState == ConnectionState.waiting) {
                return const SizedBox(
                  height: 72,
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              final low = snap.data;
              if (low == null) {
                return const Text(
                    'Historical low price data is not available for this title yet.');
              }
              final atLow = low.isAtAllTimeLow(deal.numericSalePrice);
              final dateStr = low.recordedAt != null
                  ? DateFormat('MMM d, yyyy').format(low.recordedAt!.toLocal())
                  : 'Unknown date';
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (atLow)
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      margin: const EdgeInsets.only(bottom: 12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF16A34A).withOpacity(0.18),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.local_fire_department_rounded,
                              size: 16, color: Color(0xFF16A34A)),
                          SizedBox(width: 6),
                          Text(
                            'ALL-TIME LOW PRICE!',
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 12,
                              color: Color(0xFF16A34A),
                            ),
                          ),
                        ],
                      ),
                    ),
                  Text('Current Sale: ${deal.salePrice} (-${deal.savingsPercent}%)',
                      style: TextStyle(
                          fontWeight: FontWeight.w700, color: g.textPrimary)),
                  const SizedBox(height: 6),
                  Text(
                    'All-Time Lowest: \$${low.cheapestPrice.toStringAsFixed(2)}',
                    style: TextStyle(color: g.accent, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 4),
                  Text('Recorded on: $dateStr',
                      style: TextStyle(fontSize: 12.5, color: g.textSecondary)),
                  if (deal.metacriticScore != null) ...[
                    const SizedBox(height: 8),
                    Text('Metacritic Score: ${deal.metacriticScore}/100',
                        style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: g.textPrimary)),
                  ],
                ],
              );
            },
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Close'),
            ),
            FilledButton(
              onPressed: () {
                Navigator.of(ctx).pop();
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => WebViewClaimerPage(
                      title: deal.title,
                      initialUrl: deal.dealUrl,
                      platform: deal.platform,
                      autoClaimMode: false,
                    ),
                  ),
                );
              },
              child: const Text('Open Deal'),
            ),
          ],
        );
      },
    );
  }

  Future<void> _showBacklogEditor(FreeGame game) async {
    HapticFeedback.selectionClick();
    var selectedStatus = game.playStatus;
    var selectedRating = game.userRating;
    final noteCtrl = TextEditingController(text: game.userNote);

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final g = GlassColors(Theme.of(ctx).brightness == Brightness.dark);
            return Padding(
              padding: EdgeInsets.only(
                  bottom: MediaQuery.of(ctx).viewInsets.bottom),
              child: GlassContainer(
                borderRadius: 28,
                blur: 24,
                strong: true,
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: g.textSecondary.withOpacity(0.35),
                          borderRadius: BorderRadius.circular(99),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      game.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: g.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text('Play Status',
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: g.textSecondary)),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: PlayStatus.values.map((st) {
                        final active = selectedStatus == st;
                        return ChoiceChip(
                          label: Text(st.label),
                          selected: active,
                          onSelected: (_) {
                            HapticFeedback.selectionClick();
                            setSheetState(() => selectedStatus = st);
                          },
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 14),
                    Text('Your Rating',
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: g.textSecondary)),
                    const SizedBox(height: 6),
                    Row(
                      children: List.generate(5, (i) {
                        final star = i + 1;
                        return IconButton(
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(minWidth: 38),
                          icon: Icon(
                            star <= selectedRating
                                ? Icons.star_rounded
                                : Icons.star_outline_rounded,
                            color: const Color(0xFFF59E0B),
                            size: 30,
                          ),
                          onPressed: () {
                            HapticFeedback.selectionClick();
                            setSheetState(() {
                              selectedRating =
                                  selectedRating == star ? 0 : star;
                            });
                          },
                        );
                      }),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: noteCtrl,
                      maxLines: 2,
                      decoration: InputDecoration(
                        hintText: 'Personal note (e.g. "Co-op with friends")',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: () async {
                          await DatabaseService.instance.updateBacklogInfo(
                            platform: game.platform,
                            externalId: game.externalId,
                            playStatus: selectedStatus,
                            userRating: selectedRating,
                            userNote: noteCtrl.text,
                          );
                          await _loadFromDb();
                          await _autoBackupIfSignedIn();
                          if (ctx.mounted) Navigator.of(ctx).pop();
                          if (mounted) _showToast('Saved backlog status!');
                        },
                        icon: const Icon(Icons.check_rounded),
                        label: const Text('Save to Vault'),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _showSpinVaultRoulette(List<FreeGame> claimed) async {
    if (claimed.isEmpty) {
      _showToast('Claim at least 1 game first to spin your Vault!');
      return;
    }
    final unplayed =
        claimed.where((g) => g.playStatus == PlayStatus.unplayed).toList();
    final pool = unplayed.isNotEmpty ? unplayed : claimed;
    final rng = Random();

    var currentPick = pool[rng.nextInt(pool.length)];
    var spinning = true;
    var hasStarted = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDlgState) {
            final g = GlassColors(Theme.of(ctx).brightness == Brightness.dark);

            Future<void> startSpin() async {
              setDlgState(() => spinning = true);
              for (var step = 0; step < 12; step++) {
                await Future<void>.delayed(
                    Duration(milliseconds: 55 + step * 18));
                if (!ctx.mounted) return;
                HapticFeedback.selectionClick();
                setDlgState(() {
                  currentPick = pool[rng.nextInt(pool.length)];
                });
              }
              if (ctx.mounted) {
                HapticFeedback.mediumImpact();
                setDlgState(() => spinning = false);
              }
            }

            if (!hasStarted) {
              hasStarted = true;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (ctx.mounted) startSpin();
              });
            }

            return AlertDialog(
              title: const Row(
                children: [
                  Icon(Icons.casino_rounded, color: Color(0xFFA855F7)),
                  SizedBox(width: 8),
                  Text('Spin the Vault'),
                ],
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (currentPick.imageUrl != null)
                    ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: Image.network(
                        currentPick.imageUrl!,
                        height: 120,
                        width: double.infinity,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                      ),
                    ),
                  const SizedBox(height: 12),
                  Text(
                    currentPick.title,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: g.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${currentPick.platform.label} • ${currentPick.playStatus.label}',
                    style: TextStyle(fontSize: 12.5, color: g.textSecondary),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: spinning ? null : startSpin,
                  child: const Text('Spin Again'),
                ),
                FilledButton(
                  onPressed: spinning
                      ? null
                      : () {
                          Navigator.of(ctx).pop();
                          _showGameDetails(currentPick);
                        },
                  child: const Text('Play Tonight'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _sendSingleToDiscord(FreeGame game) async {
    final ok = await WebhookService.instance.sendGamesToDiscord([game]);
    if (!mounted) return;
    _showToast(ok
        ? 'Posted ${game.title} to Discord!'
        : 'Add a Discord Webhook URL in Settings first.');
  }

  Future<void> _claimAllPending() async {
    HapticFeedback.mediumImpact();
    final pending = _games
        .where((g) => !g.isUpcoming && !g.isFreeWeekend && g.status != ClaimStatus.claimed)
        .toList();
    if (pending.isEmpty) {
      _showToast('All permanent free games are already claimed!');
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

  Future<void> _showAddWatchlistDialog({
    String? prefillId,
    String? prefillTitle,
    String? prefillThumb,
    double? prefillCurrentPrice,
    String? prefillDealId,
  }) async {
    if (prefillId != null && prefillTitle != null) {
      await _promptTargetPrice(
        gameId: prefillId,
        title: prefillTitle,
        thumbUrl: prefillThumb,
        currentPrice: prefillCurrentPrice,
        dealId: prefillDealId,
      );
      return;
    }

    final queryCtrl = TextEditingController();
    List<GameSearchResult> results = const [];
    bool searching = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('Add to Price Watchlist'),
          content: SizedBox(
            width: double.maxFinite,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: queryCtrl,
                  decoration: InputDecoration(
                    hintText: 'Search any PC game (e.g. Cyberpunk)',
                    suffixIcon: IconButton(
                      icon: const Icon(Icons.search_rounded),
                      onPressed: () async {
                        setLocal(() => searching = true);
                        final found = await DealsService.instance
                            .searchAnyGame(queryCtrl.text);
                        setLocal(() {
                          results = found;
                          searching = false;
                        });
                      },
                    ),
                    border: const OutlineInputBorder(),
                  ),
                  onSubmitted: (v) async {
                    setLocal(() => searching = true);
                    final found = await DealsService.instance.searchAnyGame(v);
                    setLocal(() {
                      results = found;
                      searching = false;
                    });
                  },
                ),
                const SizedBox(height: 12),
                if (searching)
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: CircularProgressIndicator(),
                  )
                else if (results.isNotEmpty)
                  SizedBox(
                    height: 240,
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: results.length,
                      itemBuilder: (_, i) {
                        final r = results[i];
                        return ListTile(
                          dense: true,
                          title: Text(r.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                          subtitle: Text('Current best: \$${r.cheapestPrice.toStringAsFixed(2)}'),
                          trailing: const Icon(Icons.add_alert_rounded, size: 18),
                          onTap: () {
                            Navigator.of(ctx).pop();
                            _promptTargetPrice(
                              gameId: r.gameId,
                              title: r.title,
                              thumbUrl: r.thumbUrl,
                              currentPrice: r.cheapestPrice,
                              dealId: r.cheapestDealId,
                            );
                          },
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Close'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _promptTargetPrice({
    required String gameId,
    required String title,
    String? thumbUrl,
    double? currentPrice,
    String? dealId,
  }) async {
    final suggested = currentPrice != null ? (currentPrice * 0.7).toStringAsFixed(2) : '10.00';
    final priceCtrl = TextEditingController(text: suggested);

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Watch $title'),
        content: TextField(
          controller: priceCtrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
            labelText: 'Alert me at or below (USD \$)',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              final target = double.tryParse(priceCtrl.text.trim());
              if (target == null || target <= 0) return;
              await DatabaseService.instance.upsertWatchlistItem(
                WatchlistItem(
                  gameId: gameId,
                  title: title,
                  thumbUrl: thumbUrl,
                  targetPrice: target,
                  currentPrice: currentPrice,
                  dealId: dealId,
                  updatedAt: DateTime.now(),
                ),
              );
              if (ctx.mounted) Navigator.of(ctx).pop(true);
            },
            child: const Text('Add Watch'),
          ),
        ],
      ),
    );

    if (saved == true && mounted) {
      await _loadFromDb();
      await _autoBackupIfSignedIn();
      _showToast('Added $title to your Price Watchlist!');
    }
  }

  Future<void> _showCloudLoginDialog() async {
    final tokenCtrl = TextEditingController();
    final result = await showDialog<CloudSyncResult>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cloud Account Login'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Sign in with a GitHub Personal Access Token (enable only the "gist" scope) to store your Vault & Watchlist privately under your GitHub account.',
              style: TextStyle(fontSize: 12.5, height: 1.4),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: tokenCtrl,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'GitHub Token (ghp_...)',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => const WebViewClaimerPage(
                    title: 'Create GitHub Gist Token',
                    initialUrl:
                        'https://github.com/settings/tokens/new?description=LootDrop%20Cloud%20Sync&scopes=gist',
                    platform: StorePlatform.other,
                    autoClaimMode: false,
                  ),
                ),
              );
            },
            child: const Text('Get Token'),
          ),
          FilledButton(
            onPressed: () async {
              final res = await CloudSyncService.instance
                  .signInWithToken(tokenCtrl.text);
              if (ctx.mounted) Navigator.of(ctx).pop(res);
            },
            child: const Text('Sign In & Sync'),
          ),
        ],
      ),
    );

    if (result != null && mounted) {
      final user = await CloudSyncService.instance.signedInUser;
      final sync = await CloudSyncService.instance.lastSyncTime;
      setState(() {
        _cloudUser = user;
        _cloudLastSync = sync;
      });
      await ThemeController.instance.init();
      await _loadFromDb();
      _showToast(result.message);
    }
  }

  Future<void> _exportVault() async {
    final json = await DatabaseService.instance.exportVaultJson();
    await Clipboard.setData(ClipboardData(text: json));
    if (mounted) _showToast('Vault & Watchlist backup JSON copied to clipboard!');
  }

  Future<void> _showImportDialog() async {
    final ctrl = TextEditingController();
    final imported = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Restore Vault Backup'),
        content: TextField(
          controller: ctrl,
          maxLines: 5,
          decoration: const InputDecoration(
            hintText: 'Paste your LootDrop backup JSON here...',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              try {
                final count = await DatabaseService.instance
                    .importVaultJson(ctrl.text.trim());
                if (ctx.mounted) Navigator.of(ctx).pop(count);
              } catch (_) {
                if (ctx.mounted) Navigator.of(ctx).pop(-1);
              }
            },
            child: const Text('Restore'),
          ),
        ],
      ),
    );

    if (imported != null && mounted) {
      if (imported >= 0) {
        await _loadFromDb();
        _showToast('Restored $imported game(s) to your Vault!');
      } else {
        _showToast('Invalid backup JSON.');
      }
    }
  }

  void _showGameDetails(FreeGame game) {
    HapticFeedback.selectionClick();
    final intelFuture = GameIntelService.instance.fetchIntel(
      title: game.title,
      knownSteamAppId:
          game.platform == StorePlatform.steam ? game.externalId : null,
    );

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final g = GlassColors(Theme.of(ctx).brightness == Brightness.dark);
        final isClaimed = game.status == ClaimStatus.claimed;

        return DraggableScrollableSheet(
          initialChildSize: 0.78,
          minChildSize: 0.5,
          maxChildSize: 0.94,
          expand: false,
          builder: (_, scrollCtrl) => ClipRRect(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
              child: Container(
                decoration: BoxDecoration(
                  color: g.surfaceStrong,
                  borderRadius:
                      const BorderRadius.vertical(top: Radius.circular(28)),
                  border: Border(top: BorderSide(color: g.border)),
                ),
                child: ListView(
                  controller: scrollCtrl,
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: g.textSecondary.withOpacity(0.35),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    if (game.imageUrl != null)
                      ClipRRect(
                        borderRadius: BorderRadius.circular(18),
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
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: (game.isFreeWeekend
                                    ? const Color(0xFFF59E0B)
                                    : const Color(0xFF22C55E))
                                .withOpacity(0.18),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            game.isFreeWeekend
                                ? 'FREE WEEKEND / BETA'
                                : game.originalPrice != null
                                    ? '${game.originalPrice} → KEEP FOREVER'
                                    : 'KEEP FOREVER',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              color: game.isFreeWeekend
                                  ? const Color(0xFFF59E0B)
                                  : const Color(0xFF16A34A),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      game.title,
                      style: TextStyle(
                        fontSize: 21,
                        fontWeight: FontWeight.w800,
                        color: g.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      game.description.isNotEmpty
                          ? game.description
                          : 'Limited-time 100% off giveaway.',
                      style: TextStyle(
                        fontSize: 13.5,
                        color: g.textSecondary,
                        height: 1.45,
                      ),
                    ),
                    const SizedBox(height: 14),
                    FutureBuilder<GameIntel?>(
                      future: intelFuture,
                      builder: (_, snap) {
                        if (snap.connectionState == ConnectionState.waiting) {
                          return const GlassShimmerCard(height: 90);
                        }
                        final intel = snap.data;
                        if (intel == null) return const SizedBox.shrink();
                        final compat = intel.evaluateForPc(
                          userRamGb: _pcRamGb,
                          gpuTier: _pcGpuTier,
                        );
                        final compatColor = switch (compat.level) {
                          PcCompatLevel.runsGreat => const Color(0xFF16A34A),
                          PcCompatLevel.borderline => const Color(0xFFF59E0B),
                          PcCompatLevel.mayStruggle => const Color(0xFFEF4444),
                          PcCompatLevel.unknown => g.textSecondary,
                        };

                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (intel.totalReviews > 0)
                              Row(
                                children: [
                                  const Icon(Icons.star_rounded,
                                      size: 17, color: Color(0xFFF59E0B)),
                                  const SizedBox(width: 5),
                                  Text(
                                    '${intel.positivePercent}% ${intel.reviewSummary} (${NumberFormat.compact().format(intel.totalReviews)} reviews)',
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: g.textPrimary,
                                    ),
                                  ),
                                ],
                              ),
                            if (intel.genres.isNotEmpty) ...[
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: intel.genres
                                    .map(
                                      (genre) => Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 9, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: g.surface,
                                          borderRadius: BorderRadius.circular(12),
                                          border: Border.all(color: g.subtleBorder),
                                        ),
                                        child: Text(
                                          genre,
                                          style: TextStyle(
                                              fontSize: 11, color: g.textSecondary),
                                        ),
                                      ),
                                    )
                                    .toList(),
                              ),
                            ],
                            if (intel.screenshots.isNotEmpty) ...[
                              const SizedBox(height: 14),
                              Text(
                                'Screenshots',
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: g.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 8),
                              SizedBox(
                                height: 112,
                                child: ListView.separated(
                                  scrollDirection: Axis.horizontal,
                                  itemCount: intel.screenshots.length,
                                  separatorBuilder: (_, __) =>
                                      const SizedBox(width: 8),
                                  itemBuilder: (_, idx) => ClipRRect(
                                    borderRadius: BorderRadius.circular(12),
                                    child: Image.network(
                                      intel.screenshots[idx],
                                      width: 196,
                                      height: 112,
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, __, ___) =>
                                          const SizedBox.shrink(),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                            if (intel.minPcSpecs != null &&
                                intel.minPcSpecs!.isNotEmpty) ...[
                              const SizedBox(height: 14),
                              GlassContainer(
                                borderRadius: 16,
                                padding: const EdgeInsets.all(12),
                                borderColor: compatColor.withOpacity(0.45),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Icon(Icons.computer_rounded,
                                            size: 16, color: compatColor),
                                        const SizedBox(width: 6),
                                        Text(
                                          'Can My PC Run It?',
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w800,
                                            color: g.textPrimary,
                                          ),
                                        ),
                                        const Spacer(),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 9, vertical: 3),
                                          decoration: BoxDecoration(
                                            color: compatColor.withOpacity(0.18),
                                            borderRadius: BorderRadius.circular(12),
                                          ),
                                          child: Text(
                                            compat.label,
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w800,
                                              color: compatColor,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      compat.reason,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: compatColor,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      intel.minPcSpecs!,
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: g.textSecondary,
                                        height: 1.4,
                                      ),
                                      maxLines: 8,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        );
                      },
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
                                  ? 'Preview'
                                  : isClaimed
                                      ? 'Open Store'
                                      : 'Claim Now',
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton.filledTonal(
                          tooltip: 'Post to Discord',
                          onPressed: () {
                            Navigator.of(ctx).pop();
                            _sendSingleToDiscord(game);
                          },
                          icon: const Icon(Icons.campaign_rounded),
                        ),
                        const SizedBox(width: 6),
                        IconButton.filledTonal(
                          tooltip: 'Share Link',
                          onPressed: () {
                            Navigator.of(ctx).pop();
                            _shareGame(game);
                          },
                          icon: const Icon(Icons.share_rounded),
                        ),
                        if (!game.isUpcoming) ...[
                          const SizedBox(width: 6),
                          IconButton.filledTonal(
                            tooltip: isClaimed
                                ? 'Mark as Pending'
                                : 'Mark as Claimed',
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
                              await _autoBackupIfSignedIn();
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
              ),
            ),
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
        case _StoreFilter.forever:
          if (g.isFreeWeekend) return false;
        case _StoreFilter.weekend:
          if (!g.isFreeWeekend) return false;
        case _StoreFilter.steam:
          if (g.platform != StorePlatform.steam) return false;
        case _StoreFilter.epic:
          if (g.platform != StorePlatform.epic) return false;
        case _StoreFilter.gog:
          if (g.platform != StorePlatform.gog &&
              g.platform != StorePlatform.other) {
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

  int _computeWeeklyStreak(List<FreeGame> claimed) {
    final dates = claimed
        .map((g) => g.claimedAt ?? g.discoveredAt)
        .toList();
    if (dates.isEmpty) return 0;
    final weekKeys = dates
        .map((d) => '${d.year}-${((d.difference(DateTime(d.year, 1, 1)).inDays) ~/ 7)}')
        .toSet();
    return weekKeys.length;
  }

  @override
  Widget build(BuildContext context) {
    final g = GlassColors(Theme.of(context).brightness == Brightness.dark);
    final activeNow = _games.where((e) => !e.isUpcoming).toList();
    final pendingCount =
        activeNow.where((e) => !e.isFreeWeekend && e.status != ClaimStatus.claimed).length;
    final claimedList =
        activeNow.where((e) => e.status == ClaimStatus.claimed).toList();
    final upcomingCount = _games.where((e) => e.isUpcoming).length;
    final watchHits = _watchlist.where((w) => w.isTargetHit).length;

    return Scaffold(
      extendBody: true,
      extendBodyBehindAppBar: true,
      backgroundColor: Colors.transparent,
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(kToolbarHeight),
        child: ClipRRect(
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
            child: AppBar(
              backgroundColor: g.surface,
              surfaceTintColor: Colors.transparent,
              elevation: 0,
              title: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(7),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF38BDF8), Color(0xFFA855F7)],
                      ),
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: const Icon(Icons.bolt_rounded,
                        size: 18, color: Colors.white),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    'LootDrop',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.2,
                      color: g.textPrimary,
                    ),
                  ),
                ],
              ),
              actions: [
                IconButton(
                  tooltip: 'Drop Calendar',
                  onPressed: _showDropCalendarSheet,
                  icon: Icon(Icons.calendar_month_rounded, color: g.textPrimary),
                ),
                ValueListenableBuilder<ThemeMode>(
                  valueListenable: ThemeController.instance.mode,
                  builder: (_, mode, __) {
                    final icon = switch (mode) {
                      ThemeMode.system => Icons.brightness_auto_rounded,
                      ThemeMode.dark => Icons.dark_mode_rounded,
                      ThemeMode.light => Icons.light_mode_rounded,
                    };
                    return IconButton(
                      tooltip: 'Theme: ${mode.name.toUpperCase()}',
                      onPressed: () {
                        HapticFeedback.selectionClick();
                        ThemeController.instance.cycleMode();
                      },
                      icon: Icon(icon, color: g.textPrimary),
                    );
                  },
                ),
                IconButton(
                  tooltip: 'Sync Stores',
                  onPressed: _loading
                      ? null
                      : () async {
                          HapticFeedback.lightImpact();
                          await Future.wait([_refreshOffers(), _refreshDeals()]);
                        },
                  icon: _loading
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(Icons.sync_rounded, color: g.textPrimary),
                ),
              ],
            ),
          ),
        ),
      ),
      body: GlassBackdrop(
        child: IndexedStack(
          index: _tabIndex,
          children: [
            _buildDiscoverTab(pendingCount, claimedList, upcomingCount),
            _buildDealsTab(),
            _buildLibraryTab(claimedList),
            _buildSettingsTab(),
          ],
        ),
      ),
      floatingActionButton: _tabIndex == 0 && pendingCount > 0
          ? Padding(
              padding: const EdgeInsets.only(bottom: 72),
              child: FloatingActionButton.extended(
                onPressed: _claimAllPending,
                backgroundColor: g.accent,
                foregroundColor: Colors.white,
                elevation: 4,
                icon: const Icon(Icons.rocket_launch_rounded),
                label: Text(
                  'Claim All ($pendingCount)',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            )
          : _tabIndex == 1
              ? Padding(
                  padding: const EdgeInsets.only(bottom: 72),
                  child: FloatingActionButton.extended(
                    onPressed: () => _showAddWatchlistDialog(),
                    backgroundColor: const Color(0xFFA855F7),
                    foregroundColor: Colors.white,
                    elevation: 4,
                    icon: const Icon(Icons.add_alert_rounded),
                    label: const Text(
                      'Watch Game',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                )
              : null,
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
          child: GlassContainer(
            borderRadius: 28,
            blur: 24,
            strong: true,
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _GlassNavItem(
                  icon: Icons.explore_rounded,
                  label: 'Free',
                  selected: _tabIndex == 0,
                  badgeCount: pendingCount,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() => _tabIndex = 0);
                  },
                ),
                _GlassNavItem(
                  icon: Icons.local_offer_rounded,
                  label: 'Deals',
                  selected: _tabIndex == 1,
                  badgeCount: watchHits,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() => _tabIndex = 1);
                  },
                ),
                _GlassNavItem(
                  icon: Icons.collections_bookmark_rounded,
                  label: 'Vault',
                  selected: _tabIndex == 2,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() => _tabIndex = 2);
                  },
                ),
                _GlassNavItem(
                  icon: Icons.tune_rounded,
                  label: 'Settings',
                  selected: _tabIndex == 3,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() => _tabIndex = 3);
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDiscoverTab(
    int pending,
    List<FreeGame> claimedList,
    int upcoming,
  ) {
    final g = GlassColors(Theme.of(context).brightness == Brightness.dark);
    final topPad = MediaQuery.of(context).padding.top + kToolbarHeight + 12;
    final freeNow =
        _applyFilters(_games.where((e) => !e.isUpcoming).toList());
    final comingSoon =
        _applyFilters(_games.where((e) => e.isUpcoming).toList());
    final featured = _games
        .where((e) =>
            !e.isUpcoming &&
            !e.isFreeWeekend &&
            e.status != ClaimStatus.claimed &&
            e.imageUrl != null)
        .take(5)
        .toList();

    return RefreshIndicator(
      edgeOffset: topPad,
      onRefresh: _refreshOffers,
      child: ListView(
        padding: EdgeInsets.fromLTRB(0, topPad, 0, 150),
        children: [
          if (_games.any((e) => e.isExpiringSoon))
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: GestureDetector(
                onTap: _showDropCalendarSheet,
                child: GlassContainer(
                  borderRadius: 18,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                  borderColor: const Color(0xFFEF4444).withOpacity(0.60),
                  child: Row(
                    children: [
                      const Icon(Icons.timer_rounded,
                          color: Color(0xFFEF4444), size: 22),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          '${_games.where((e) => e.isExpiringSoon).length} free game(s) expiring in under 24h! Tap to view schedule.',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: g.textPrimary,
                          ),
                        ),
                      ),
                      const Icon(Icons.chevron_right_rounded,
                          color: Color(0xFFEF4444)),
                    ],
                  ),
                ),
              ),
            ),
          if (_availableUpdate != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: GlassContainer(
                borderRadius: 18,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                borderColor: const Color(0xFF38BDF8).withOpacity(0.55),
                child: Row(
                  children: [
                    const Icon(Icons.system_update_rounded,
                        color: Color(0xFF38BDF8)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Update Ready • v${_availableUpdate!.latestVersion}',
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 13.5,
                              color: g.textPrimary,
                            ),
                          ),
                          Text(
                            'Tap to view notes & download APK',
                            style:
                                TextStyle(fontSize: 11.5, color: g.textSecondary),
                          ),
                        ],
                      ),
                    ),
                    FilledButton(
                      onPressed: () => _showUpdateDialog(_availableUpdate!),
                      child: const Text('Update'),
                    ),
                  ],
                ),
              ),
            ),

          if (featured.isNotEmpty &&
              _searchQuery.isEmpty &&
              _storeFilter == _StoreFilter.all) ...[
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
                        ? g.accent
                        : g.textSecondary.withOpacity(0.3),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 14),
          ],

          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Expanded(
                  child: _StatTile(
                    label: 'Free Now',
                    value: '$pending',
                    color: const Color(0xFF0EA5E9),
                    icon: Icons.local_fire_department_rounded,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _StatTile(
                    label: 'Saved Value',
                    value: _formatSavedTotal(claimedList),
                    color: const Color(0xFF16A34A),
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

          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: GlassContainer(
              borderRadius: 16,
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: TextField(
                controller: _searchCtrl,
                onChanged: (v) => setState(() => _searchQuery = v.trim()),
                style: TextStyle(color: g.textPrimary),
                decoration: InputDecoration(
                  hintText: 'Search Steam, Epic, GOG giveaways...',
                  hintStyle: TextStyle(color: g.textSecondary),
                  prefixIcon:
                      Icon(Icons.search_rounded, size: 20, color: g.textSecondary),
                  suffixIcon: _searchQuery.isNotEmpty
                      ? IconButton(
                          icon: Icon(Icons.close_rounded,
                              size: 18, color: g.textSecondary),
                          onPressed: () {
                            _searchCtrl.clear();
                            setState(() => _searchQuery = '');
                          },
                        )
                      : null,
                  border: InputBorder.none,
                  contentPadding: const EdgeInsets.symmetric(vertical: 14),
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
                  _StoreFilter.all => 'All',
                  _StoreFilter.forever => 'Keep Forever',
                  _StoreFilter.weekend => 'Free Weekends',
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
                    onSelected: (_) {
                      HapticFeedback.selectionClick();
                      setState(() => _storeFilter = f);
                    },
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 16),

          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const _SectionHeader(
                  title: 'Free Right Now',
                  subtitle: 'Tap any game for reviews, screenshots & PC fit',
                ),
                const SizedBox(height: 10),
                if (_loading && _games.isEmpty) ...[
                  const GlassShimmerCard(height: 220),
                  const GlassShimmerCard(height: 220),
                ] else if (freeNow.isEmpty)
                  const _EmptyStateCard(
                    message:
                        'No active freebies match this filter.\nPull down to refresh Steam, Epic & GOG.',
                  )
                else
                  ...freeNow.map(
                    (game) => _GlassGameCard(
                      game: game,
                      onTap: () => _showGameDetails(game),
                      onClaim: () => _openClaimer(game),
                      onBookmark: () => _toggleBookmark(game),
                      onShare: () => _shareGame(game),
                    ),
                  ),
                if (comingSoon.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  const _SectionHeader(
                    title: 'Coming Next Week',
                    subtitle: 'Bookmark upcoming Epic drops so you never miss them',
                  ),
                  const SizedBox(height: 10),
                  ...comingSoon.map(
                    (game) => _GlassGameCard(
                      game: game,
                      onTap: () => _showGameDetails(game),
                      onClaim: () => _openClaimer(game),
                      onBookmark: () => _toggleBookmark(game),
                      onShare: () => _shareGame(game),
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

  Widget _buildDealsTab() {
    final g = GlassColors(Theme.of(context).brightness == Brightness.dark);
    final topPad = MediaQuery.of(context).padding.top + kToolbarHeight + 12;

    return RefreshIndicator(
      edgeOffset: topPad,
      onRefresh: _refreshDeals,
      child: ListView(
        padding: EdgeInsets.fromLTRB(16, topPad, 16, 150),
        children: [
          if (_watchlist.isNotEmpty) ...[
            const _SectionHeader(
              title: 'Your Price Watchlist',
              subtitle: 'Alerts highlight green when a game hits your target price',
            ),
            const SizedBox(height: 10),
            ..._watchlist.map(
              (w) => GlassContainer(
                margin: const EdgeInsets.only(bottom: 10),
                borderRadius: 16,
                borderColor: w.isTargetHit
                    ? const Color(0xFF16A34A).withOpacity(0.65)
                    : null,
                child: ListTile(
                  leading: w.thumbUrl != null
                      ? ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: Image.network(
                            w.thumbUrl!,
                            width: 54,
                            height: 40,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) =>
                                const Icon(Icons.notifications_active_rounded),
                          ),
                        )
                      : const Icon(Icons.notifications_active_rounded),
                  title: Text(
                    w.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontWeight: FontWeight.w700, color: g.textPrimary),
                  ),
                  subtitle: Text(
                    w.isTargetHit
                        ? 'TARGET HIT! Now \$${w.currentPrice!.toStringAsFixed(2)} (target ≤ \$${w.targetPrice.toStringAsFixed(2)})'
                        : 'Target ≤ \$${w.targetPrice.toStringAsFixed(2)} • Now ${w.currentPrice != null ? "\$${w.currentPrice!.toStringAsFixed(2)}" : "checking..."}',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: w.isTargetHit ? FontWeight.w700 : FontWeight.w400,
                      color: w.isTargetHit
                          ? const Color(0xFF16A34A)
                          : g.textSecondary,
                    ),
                  ),
                  trailing: IconButton(
                    icon: const Icon(Icons.delete_outline_rounded, size: 19),
                    onPressed: () async {
                      await DatabaseService.instance.removeWatchlistItem(w.gameId);
                      await _loadFromDb();
                      await _autoBackupIfSignedIn();
                    },
                  ),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => WebViewClaimerPage(
                        title: w.title,
                        initialUrl: w.dealUrl,
                        platform: StorePlatform.steam,
                        autoClaimMode: false,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
          ],

          const _SectionHeader(
            title: '75%–95% Off Mega Deals',
            subtitle: 'Tap the bell on any deal to set a custom target price',
          ),
          const SizedBox(height: 12),
          if (_loadingDeals && _deals.isEmpty) ...[
            const GlassShimmerCard(height: 92),
            const GlassShimmerCard(height: 92),
            const GlassShimmerCard(height: 92),
          ] else if (_deals.isEmpty)
            const _EmptyStateCard(
              message: 'No mega deals loaded yet.\nPull down to refresh.',
            )
          else
            ..._deals.map(
              (deal) => GlassContainer(
                margin: const EdgeInsets.only(bottom: 12),
                borderRadius: 18,
                child: InkWell(
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => WebViewClaimerPage(
                        title: deal.title,
                        initialUrl: deal.dealUrl,
                        platform: deal.platform,
                        autoClaimMode: false,
                      ),
                    ),
                  ),
                  child: Row(
                    children: [
                      if (deal.thumbUrl != null)
                        ClipRRect(
                          borderRadius: const BorderRadius.horizontal(
                              left: Radius.circular(18)),
                          child: Image.network(
                            deal.thumbUrl!,
                            width: 112,
                            height: 86,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => const SizedBox(
                              width: 112,
                              height: 86,
                              child: Icon(Icons.local_offer_rounded),
                            ),
                          ),
                        ),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(10, 8, 4, 8),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 7, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF16A34A),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      '-${deal.savingsPercent}%',
                                      style: const TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    deal.platform.label,
                                    style: TextStyle(
                                        fontSize: 11, color: g.textSecondary),
                                  ),
                                  if (deal.metacriticScore != null) ...[
                                    const SizedBox(width: 6),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 5, vertical: 1),
                                      decoration: BoxDecoration(
                                        color: (deal.metacriticScore! >= 75
                                                ? const Color(0xFF16A34A)
                                                : const Color(0xFFF59E0B))
                                            .withOpacity(0.18),
                                        borderRadius: BorderRadius.circular(5),
                                      ),
                                      child: Text(
                                        'MC ${deal.metacriticScore}',
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w800,
                                          color: deal.metacriticScore! >= 75
                                              ? const Color(0xFF16A34A)
                                              : const Color(0xFFF59E0B),
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                deal.title,
                                style: TextStyle(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w700,
                                  color: g.textPrimary,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 4),
                              Row(
                                children: [
                                  Text(
                                    deal.normalPrice,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: g.textSecondary,
                                      decoration: TextDecoration.lineThrough,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    deal.salePrice,
                                    style: const TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFF16A34A),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: 'Check historical low',
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                                minWidth: 34, minHeight: 34),
                            icon: const Icon(Icons.history_rounded,
                                size: 19, color: Color(0xFFF59E0B)),
                            onPressed: () => _showHistoricalLowDialog(deal),
                          ),
                          IconButton(
                            tooltip: 'Watch target price',
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                                minWidth: 34, minHeight: 34),
                            icon: Icon(Icons.add_alert_outlined,
                                size: 19, color: g.accent),
                        onPressed: () => _showAddWatchlistDialog(
                          prefillId: deal.gameId,
                          prefillTitle: deal.title,
                          prefillThumb: deal.thumbUrl,
                          prefillCurrentPrice: deal.numericSalePrice,
                          prefillDealId: deal.dealId,
                        ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildLibraryTab(List<FreeGame> claimed) {
    final g = GlassColors(Theme.of(context).brightness == Brightness.dark);
    final topPad = MediaQuery.of(context).padding.top + kToolbarHeight + 12;
    final savedTotal = _formatSavedTotal(claimed);
    final streak = _computeWeeklyStreak(claimed);
    final total = claimed.isEmpty ? 1 : claimed.length;
    final steamCount =
        claimed.where((c) => c.platform == StorePlatform.steam).length;
    final epicCount =
        claimed.where((c) => c.platform == StorePlatform.epic).length;
    final otherCount = claimed.length - steamCount - epicCount;

    return ListView(
      padding: EdgeInsets.fromLTRB(16, topPad, 16, 110),
      children: [
        GlassContainer(
          borderRadius: 22,
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.emoji_events_rounded,
                      size: 36, color: Color(0xFFF59E0B)),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${claimed.length} Claimed • $savedTotal Saved',
                          style: TextStyle(
                            fontSize: 17.5,
                            fontWeight: FontWeight.w800,
                            color: g.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Active Claim Streak: $streak week${streak == 1 ? '' : 's'}',
                          style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: g.accent),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              _VaultBarRow(
                label: 'Epic Games',
                count: epicCount,
                fraction: epicCount / total,
                color: const Color(0xFFA855F7),
              ),
              const SizedBox(height: 8),
              _VaultBarRow(
                label: 'Steam',
                count: steamCount,
                fraction: steamCount / total,
                color: const Color(0xFF0EA5E9),
              ),
              const SizedBox(height: 8),
              _VaultBarRow(
                label: 'GOG & Others',
                count: otherCount,
                fraction: otherCount / total,
                color: const Color(0xFFEC4899),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: () => _showSpinVaultRoulette(claimed),
                      icon: const Icon(Icons.casino_rounded, size: 18),
                      label: const Text('Spin Vault'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _shareVaultFlex(claimed),
                      icon: const Icon(Icons.share_rounded, size: 18),
                      label: const Text('Share Flex'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final entry in const [
                ('all', 'All'),
                ('unplayed', 'Unplayed'),
                ('playing', 'Playing'),
                ('completed', 'Completed'),
                ('dropped', 'Dropped'),
              ])
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(entry.$2),
                    selected: _vaultStatusFilter == entry.$1,
                    onSelected: (_) {
                      HapticFeedback.selectionClick();
                      setState(() => _vaultStatusFilter = entry.$1);
                    },
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (claimed.isEmpty)
          const _EmptyStateCard(
            message:
                'Your Vault is empty.\nClaim any free game from Free to start building your stats.',
          )
        else
          ...claimed
              .where((g) =>
                  _vaultStatusFilter == 'all' ||
                  g.playStatus.name == _vaultStatusFilter)
              .map(
                (game) => Column(
                  children: [
                    _GlassGameCard(
                      game: game,
                      onTap: () => _showGameDetails(game),
                      onClaim: () => _openClaimer(game),
                      onBookmark: () => _toggleBookmark(game),
                      onShare: () => _shareGame(game),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 0, 4, 14),
                      child: GestureDetector(
                        onTap: () => _showBacklogEditor(game),
                        child: GlassContainer(
                          borderRadius: 14,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 8),
                          child: Row(
                            children: [
                              Icon(Icons.playlist_add_check_rounded,
                                  size: 16, color: g.accent),
                              const SizedBox(width: 6),
                              Text(
                                game.playStatus.label,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: g.textPrimary,
                                ),
                              ),
                              if (game.userRating > 0) ...[
                                const SizedBox(width: 10),
                                Text(
                                  '★' * game.userRating,
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    color: Color(0xFFF59E0B),
                                  ),
                                ),
                              ],
                              if (game.userNote.isNotEmpty) ...[
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    game.userNote,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: g.textSecondary,
                                    ),
                                  ),
                                ),
                              ] else
                                const Spacer(),
                              Text(
                                'Edit',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: g.accent,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
      ],
    );
  }

  Widget _buildSettingsTab() {
    final g = GlassColors(Theme.of(context).brightness == Brightness.dark);
    final topPad = MediaQuery.of(context).padding.top + kToolbarHeight + 12;

    return ListView(
      padding: EdgeInsets.fromLTRB(16, topPad, 16, 110),
      children: [
        const _SectionHeader(
          title: 'Cloud Account & Recovery',
          subtitle: 'Save your Vault & Watchlist so uninstalling never loses data',
        ),
        const SizedBox(height: 10),
        GlassContainer(
          borderRadius: 20,
          padding: const EdgeInsets.all(16),
          child: _cloudUser.isEmpty
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.cloud_off_rounded, color: g.accent),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Not signed in to Cloud Sync',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: g.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Connect your GitHub account (private Gist) to auto-save claimed games, watchlist, and settings across reinstalls.',
                      style: TextStyle(fontSize: 12.5, color: g.textSecondary),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: _showCloudLoginDialog,
                        icon: const Icon(Icons.cloud_done_rounded),
                        label: const Text('Login to Cloud Sync'),
                      ),
                    ),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.cloud_done_rounded,
                            color: Color(0xFF16A34A)),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Signed in as @$_cloudUser',
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: g.textPrimary,
                                ),
                              ),
                              if (_cloudLastSync.isNotEmpty)
                                Text(
                                  'Last synced: ${DateFormat.MMMd().add_jm().format(DateTime.tryParse(_cloudLastSync) ?? DateTime.now())}',
                                  style: TextStyle(
                                      fontSize: 11.5, color: g.textSecondary),
                                ),
                            ],
                          ),
                        ),
                        TextButton(
                          onPressed: () async {
                            await CloudSyncService.instance.signOut();
                            if (mounted) {
                              setState(() {
                                _cloudUser = '';
                                _cloudLastSync = '';
                              });
                              _showToast('Signed out of Cloud Sync.');
                            }
                          },
                          child: const Text('Sign Out'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton.tonalIcon(
                            onPressed: _cloudBusy
                                ? null
                                : () async {
                                    setState(() => _cloudBusy = true);
                                    final r = await CloudSyncService.instance
                                        .backupToCloud();
                                    final t = await CloudSyncService.instance
                                        .lastSyncTime;
                                    if (mounted) {
                                      setState(() {
                                        _cloudBusy = false;
                                        _cloudLastSync = t;
                                      });
                                      _showToast(r.message);
                                    }
                                  },
                            icon: const Icon(Icons.cloud_upload_rounded, size: 18),
                            label: const Text('Sync Now'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _cloudBusy
                                ? null
                                : () async {
                                    setState(() => _cloudBusy = true);
                                    final r = await CloudSyncService.instance
                                        .restoreFromCloud();
                                    await _loadFromDb();
                                    if (mounted) {
                                      setState(() => _cloudBusy = false);
                                      _showToast(r.message);
                                    }
                                  },
                            icon:
                                const Icon(Icons.cloud_download_rounded, size: 18),
                            label: const Text('Restore'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
        ),
        const SizedBox(height: 20),

        const _SectionHeader(
          title: 'My PC Profile ("Can I Run It?")',
          subtitle: 'Used to rate PC compatibility inside game detail sheets',
        ),
        const SizedBox(height: 10),
        GlassContainer(
          borderRadius: 18,
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.memory_rounded),
                title: const Text('System RAM'),
                trailing: DropdownButton<int>(
                  value: _pcRamGb,
                  underline: const SizedBox.shrink(),
                  items: const [
                    DropdownMenuItem(value: 4, child: Text('4 GB')),
                    DropdownMenuItem(value: 8, child: Text('8 GB')),
                    DropdownMenuItem(value: 16, child: Text('16 GB')),
                    DropdownMenuItem(value: 32, child: Text('32 GB')),
                    DropdownMenuItem(value: 64, child: Text('64 GB+')),
                  ],
                  onChanged: (val) async {
                    if (val == null) return;
                    setState(() => _pcRamGb = val);
                    await DatabaseService.instance.setSetting('pc_ram_gb', '$val');
                  },
                ),
              ),
              Divider(height: 1, color: g.subtleBorder),
              ListTile(
                leading: const Icon(Icons.developer_board_rounded),
                title: const Text('Graphics (GPU) Tier'),
                trailing: DropdownButton<String>(
                  value: _pcGpuTier,
                  underline: const SizedBox.shrink(),
                  items: const [
                    DropdownMenuItem(value: 'integrated', child: Text('Integrated')),
                    DropdownMenuItem(value: 'entry', child: Text('Entry (GTX/RX)')),
                    DropdownMenuItem(value: 'mid', child: Text('Mid (RTX 3060)')),
                    DropdownMenuItem(value: 'high', child: Text('High (RTX 4070+)')),
                  ],
                  onChanged: (val) async {
                    if (val == null) return;
                    setState(() => _pcGpuTier = val);
                    await DatabaseService.instance.setSetting('pc_gpu_tier', val);
                  },
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),

        const _SectionHeader(
          title: 'Appearance',
          subtitle: 'Auto follows your phone system Dark/Light mode',
        ),
        const SizedBox(height: 10),
        GlassContainer(
          borderRadius: 18,
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ValueListenableBuilder<ThemeMode>(
                valueListenable: ThemeController.instance.mode,
                builder: (_, currentMode, __) {
                  return SegmentedButton<ThemeMode>(
                    segments: const [
                      ButtonSegment(
                        value: ThemeMode.system,
                        label: Text('Auto'),
                        icon: Icon(Icons.brightness_auto_rounded, size: 17),
                      ),
                      ButtonSegment(
                        value: ThemeMode.light,
                        label: Text('Light'),
                        icon: Icon(Icons.light_mode_rounded, size: 17),
                      ),
                      ButtonSegment(
                        value: ThemeMode.dark,
                        label: Text('Dark'),
                        icon: Icon(Icons.dark_mode_rounded, size: 17),
                      ),
                    ],
                    selected: {currentMode},
                    onSelectionChanged: (selection) {
                      HapticFeedback.selectionClick();
                      ThemeController.instance.setMode(selection.first);
                    },
                  );
                },
              ),
              const SizedBox(height: 14),
              Text(
                'Liquid Glass Accent Palette',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: g.textSecondary,
                ),
              ),
              const SizedBox(height: 10),
              ValueListenableBuilder<GlassAccent>(
                valueListenable: ThemeController.instance.accent,
                builder: (_, currentAccent, __) {
                  return Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: GlassAccent.values.map((pal) {
                      final selected = pal == currentAccent;
                      return GestureDetector(
                        onTap: () {
                          HapticFeedback.selectionClick();
                          ThemeController.instance.setAccent(pal);
                        },
                        child: Column(
                          children: [
                            Container(
                              width: 38,
                              height: 38,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                gradient: LinearGradient(
                                  colors: [pal.orbOne, pal.orbTwo],
                                ),
                                border: Border.all(
                                  color: selected
                                      ? Colors.white
                                      : Colors.transparent,
                                  width: 2.5,
                                ),
                                boxShadow: selected
                                    ? [
                                        BoxShadow(
                                          color: pal.orbOne.withOpacity(0.55),
                                          blurRadius: 10,
                                        ),
                                      ]
                                    : null,
                              ),
                              child: selected
                                  ? const Icon(Icons.check_rounded,
                                      size: 18, color: Colors.white)
                                  : null,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              pal.label,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: selected
                                    ? FontWeight.w800
                                    : FontWeight.w500,
                                color: selected
                                    ? g.textPrimary
                                    : g.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      );
                    }).toList(),
                  );
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),

        const _SectionHeader(
          title: 'Steam Library Auto-Sync',
          subtitle: 'Auto-mark Steam giveaways you already own',
        ),
        const SizedBox(height: 10),
        GlassContainer(
          borderRadius: 18,
          padding: const EdgeInsets.all(14),
          child: Column(
            children: [
              TextField(
                controller: _steamProfileCtrl,
                style: TextStyle(color: g.textPrimary, fontSize: 13),
                decoration: InputDecoration(
                  hintText: 'Steam Vanity ID or 17-digit SteamID64',
                  hintStyle: TextStyle(color: g.textSecondary),
                  prefixIcon: const Icon(Icons.sports_esports_rounded, size: 20),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () async {
                    final val = _steamProfileCtrl.text.trim();
                    await DatabaseService.instance.setSetting('steam_profile', val);
                    final matched = await SteamSyncService.instance
                        .syncOwnedSteamGames(val)
                        .catchError((_) => 0);
                    await _loadFromDb();
                    if (mounted) {
                      _showToast(matched > 0
                          ? 'Auto-marked $matched owned Steam game(s)!'
                          : 'Saved Steam ID (ensure Steam Game Details are Public).');
                    }
                  },
                  child: const Text('Save & Sync Steam Library'),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),

        const _SectionHeader(
          title: 'Store Sessions',
          subtitle: 'Sign in once to persist WebView login cookies',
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
        const SizedBox(height: 20),

        const _SectionHeader(
          title: 'Discord Squad Alerts',
          subtitle: 'Auto-post new free games to your Discord server',
        ),
        const SizedBox(height: 10),
        GlassContainer(
          borderRadius: 18,
          padding: const EdgeInsets.all(14),
          child: Column(
            children: [
              TextField(
                controller: _webhookCtrl,
                style: TextStyle(color: g.textPrimary, fontSize: 13),
                decoration: InputDecoration(
                  hintText: 'https://discord.com/api/webhooks/...',
                  hintStyle: TextStyle(color: g.textSecondary),
                  prefixIcon: const Icon(Icons.campaign_rounded, size: 20),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () async {
                    await DatabaseService.instance
                        .setSetting('discord_webhook', _webhookCtrl.text.trim());
                    if (mounted) _showToast('Saved Discord webhook!');
                  },
                  child: const Text('Save Webhook'),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),

        const _SectionHeader(
          title: 'Preferences, Updates & Backup',
          subtitle: 'Sources, region, app updates & offline JSON backup',
        ),
        const SizedBox(height: 10),
        GlassContainer(
          borderRadius: 18,
          child: Column(
            children: [
              SwitchListTile(
                secondary: const Icon(Icons.auto_awesome_rounded),
                title: const Text('Include GOG, Betas & Extra Giveaways'),
                subtitle: const Text('Adds GamerPower live feed'),
                value: _includeExtraStores,
                onChanged: (val) async {
                  setState(() => _includeExtraStores = val);
                  await DatabaseService.instance
                      .setSetting('extra_stores', val ? '1' : '0');
                  await _refreshOffers();
                },
              ),
              Divider(height: 1, color: g.subtleBorder),
              ListTile(
                leading: const Icon(Icons.public_rounded),
                title: const Text('Epic Store Region'),
                trailing: DropdownButton<String>(
                  value: _countryCode,
                  underline: const SizedBox.shrink(),
                  items: const [
                    DropdownMenuItem(value: 'IN', child: Text('India (IN)')),
                    DropdownMenuItem(value: 'US', child: Text('USA (US)')),
                    DropdownMenuItem(value: 'GB', child: Text('UK (GB)')),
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
              Divider(height: 1, color: g.subtleBorder),
              ListTile(
                leading: const Icon(Icons.update_rounded),
                title: const Text('Auto-Sync Interval'),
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
              Divider(height: 1, color: g.subtleBorder),
              ListTile(
                leading: const Icon(Icons.backup_rounded),
                title: const Text('Copy Backup JSON'),
                onTap: _exportVault,
              ),
              Divider(height: 1, color: g.subtleBorder),
              ListTile(
                leading: const Icon(Icons.restore_rounded),
                title: const Text('Restore from JSON'),
                onTap: _showImportDialog,
              ),
              Divider(height: 1, color: g.subtleBorder),
              ListTile(
                leading: const Icon(Icons.notifications_active_outlined),
                title: const Text('Test Alert Notification'),
                trailing: FilledButton.tonal(
                  onPressed: () =>
                      NotificationService.instance.sendTestNotification(),
                  child: const Text('Test'),
                ),
              ),
              Divider(height: 1, color: g.subtleBorder),
              ListTile(
                leading: const Icon(Icons.system_update_rounded),
                title: const Text('Check for App Updates'),
                subtitle: Text('Installed: v${UpdateService.currentVersion}'),
                trailing: _checkingUpdate
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : FilledButton.tonal(
                        onPressed: () => _checkForAppUpdate(silent: false),
                        child: const Text('Check'),
                      ),
              ),
              Divider(height: 1, color: g.subtleBorder),
              ListTile(
                leading: const Icon(Icons.delete_outline_rounded,
                    color: Color(0xFFEF4444)),
                title: const Text('Reset Local Cache'),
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

class _VaultBarRow extends StatelessWidget {
  final String label;
  final int count;
  final double fraction;
  final Color color;

  const _VaultBarRow({
    required this.label,
    required this.count,
    required this.fraction,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final g = GlassColors(Theme.of(context).brightness == Brightness.dark);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(label,
                style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: g.textPrimary)),
            const Spacer(),
            Text('$count',
                style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: color)),
          ],
        ),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: fraction.clamp(0.0, 1.0),
            minHeight: 7,
            color: color,
            backgroundColor: g.subtleBorder,
          ),
        ),
      ],
    );
  }
}

class _GlassNavItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final int badgeCount;
  final VoidCallback onTap;

  const _GlassNavItem({
    required this.icon,
    required this.label,
    required this.selected,
    this.badgeCount = 0,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final g = GlassColors(Theme.of(context).brightness == Brightness.dark);

    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? g.accent.withOpacity(0.18) : Colors.transparent,
          borderRadius: BorderRadius.circular(22),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Badge(
              isLabelVisible: badgeCount > 0 && !selected,
              label: Text('$badgeCount'),
              child: Icon(
                icon,
                size: 20,
                color: selected ? g.accent : g.textSecondary,
              ),
            ),
            if (selected) ...[
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: g.accent,
                ),
              ),
            ],
          ],
        ),
      ),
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
        borderRadius: BorderRadius.circular(24),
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
                    Colors.black.withOpacity(0.12),
                    Colors.black.withOpacity(0.84),
                  ],
                ),
              ),
            ),
            Positioned(
              top: 12,
              left: 12,
              child: _PlatformBadge(platform: game.platform, onDarkPhoto: true),
            ),
            if (game.originalPrice != null)
              Positioned(
                top: 12,
                right: 12,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 4),
                      color: Colors.black.withOpacity(0.45),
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
    final g = GlassColors(Theme.of(context).brightness == Brightness.dark);

    return GlassContainer(
      borderRadius: 16,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(height: 6),
          Text(
            value,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: g.textPrimary,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          Text(
            label,
            style: TextStyle(fontSize: 11.5, color: g.textSecondary),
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
    final g = GlassColors(Theme.of(context).brightness == Brightness.dark);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w800,
            color: g.textPrimary,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          subtitle,
          style: TextStyle(fontSize: 12.5, color: g.textSecondary),
        ),
      ],
    );
  }
}

class _PlatformBadge extends StatelessWidget {
  final StorePlatform platform;
  final bool onDarkPhoto;

  const _PlatformBadge({required this.platform, this.onDarkPhoto = false});

  @override
  Widget build(BuildContext context) {
    final color = switch (platform) {
      StorePlatform.steam => const Color(0xFF0EA5E9),
      StorePlatform.epic => const Color(0xFFA855F7),
      StorePlatform.gog => const Color(0xFFEC4899),
      StorePlatform.other => const Color(0xFFF59E0B),
    };
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: onDarkPhoto
                ? Colors.black.withOpacity(0.55)
                : color.withOpacity(0.18),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: color.withOpacity(0.55)),
          ),
          child: Text(
            platform.label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: onDarkPhoto ? Colors.white : color,
            ),
          ),
        ),
      ),
    );
  }
}

class _GlassGameCard extends StatelessWidget {
  final FreeGame game;
  final VoidCallback onTap;
  final VoidCallback onClaim;
  final VoidCallback onBookmark;
  final VoidCallback onShare;

  const _GlassGameCard({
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
    return game.isFreeWeekend ? 'Temporary Free Weekend / Beta' : 'Limited-time giveaway';
  }

  @override
  Widget build(BuildContext context) {
    final g = GlassColors(Theme.of(context).brightness == Brightness.dark);
    final isClaimed = game.status == ClaimStatus.claimed;

    return GlassContainer(
      margin: const EdgeInsets.only(bottom: 14),
      borderRadius: 22,
      borderColor: game.isExpiringSoon
          ? const Color(0xFFEF4444).withOpacity(0.55)
          : isClaimed
              ? const Color(0xFF22C55E).withOpacity(0.40)
              : null,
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
                Positioned(
                  top: 10,
                  left: 10,
                  child: _PlatformBadge(
                      platform: game.platform, onDarkPhoto: true),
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
                          : game.isFreeWeekend
                              ? const Color(0xFFD97706)
                              : game.isUpcoming
                                  ? const Color(0xFF6366F1)
                                  : isClaimed
                                      ? const Color(0xFF16A34A)
                                      : const Color(0xFF0284C7),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      game.isExpiringSoon
                          ? 'EXPIRING SOON'
                          : game.isFreeWeekend
                              ? 'FREE WEEKEND'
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
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: BackdropFilter(
                        filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 9, vertical: 4),
                          color: Colors.black.withOpacity(0.55),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                game.originalPrice!,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: Color(0xFFCBD5E1),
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
                    ),
                  ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          game.title,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: g.textPrimary,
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
                                  ? const Color(0xFFEF4444)
                                  : g.textSecondary,
                            ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: Text(
                                _formatTiming(),
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: game.isExpiringSoon
                                      ? const Color(0xFFEF4444)
                                      : g.textSecondary,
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
                          : g.textSecondary,
                      size: 21,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Share',
                    onPressed: onShare,
                    icon: Icon(
                      Icons.share_outlined,
                      color: g.textSecondary,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 4),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: game.isUpcoming
                          ? g.textSecondary.withOpacity(0.22)
                          : isClaimed
                              ? const Color(0xFF16A34A).withOpacity(0.18)
                              : g.accent,
                      foregroundColor: game.isUpcoming
                          ? g.textPrimary
                          : isClaimed
                              ? const Color(0xFF16A34A)
                              : Colors.white,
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
    final g = GlassColors(Theme.of(context).brightness == Brightness.dark);
    final color = switch (platform) {
      StorePlatform.steam => const Color(0xFF0EA5E9),
      StorePlatform.epic => const Color(0xFFA855F7),
      StorePlatform.gog => const Color(0xFFEC4899),
      StorePlatform.other => const Color(0xFFF59E0B),
    };

    return GlassContainer(
      borderRadius: 18,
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
          style: TextStyle(fontWeight: FontWeight.w700, color: g.textPrimary),
        ),
        subtitle: Text(
          subtitle,
          style: TextStyle(fontSize: 12.5, color: g.textSecondary),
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
    final g = GlassColors(Theme.of(context).brightness == Brightness.dark);

    return GlassContainer(
      borderRadius: 20,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 34),
      child: Column(
        children: [
          Icon(Icons.videogame_asset_off_outlined,
              size: 40, color: g.textSecondary),
          const SizedBox(height: 10),
          Text(
            message,
            textAlign: TextAlign.center,
            style: TextStyle(color: g.textSecondary, height: 1.4),
          ),
        ],
      ),
    );
  }
}
