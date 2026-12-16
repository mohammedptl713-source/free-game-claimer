import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/free_game.dart';
import '../services/currency_service.dart';
import '../services/trending_service.dart';
import '../services/update_service.dart';
import '../services/v9_storage_service.dart';
import '../services/widget_bridge.dart';
import 'glass_widgets.dart';

/// Custom Liquid Glass Price History Line Chart
class PriceHistoryChartWidget extends StatelessWidget {
  final List<double> points;
  final Color accent;
  final String Function(double) formatPrice;

  const PriceHistoryChartWidget({
    super.key,
    required this.points,
    required this.accent,
    required this.formatPrice,
  });

  @override
  Widget build(BuildContext context) {
    if (points.length < 2) return const SizedBox.shrink();
    final minP = points.reduce((a, b) => a < b ? a : b);
    final maxP = points.reduce((a, b) => a > b ? a : b);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Price Trend (6 Months)',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: Theme.of(context).colorScheme.onSurface.withOpacity(0.75),
              ),
            ),
            Text(
              'Low: ${formatPrice(minP)}  •  High: ${formatPrice(maxP)}',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: accent,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 84,
          width: double.infinity,
          child: CustomPaint(
            painter: _PriceChartPainter(points: points, color: accent),
          ),
        ),
      ],
    );
  }
}

class _PriceChartPainter extends CustomPainter {
  final List<double> points;
  final Color color;

  _PriceChartPainter({required this.points, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final maxV = points.reduce((a, b) => a > b ? a : b);
    final minV = points.reduce((a, b) => a < b ? a : b);
    final range = (maxV - minV).abs() < 0.01 ? 1.0 : (maxV - minV);

    final path = Path();
    final fillPath = Path();
    final stepX = size.width / (points.length - 1);

    for (int i = 0; i < points.length; i++) {
      final x = i * stepX;
      final norm = (points[i] - minV) / range;
      final y = size.height - 10 - (norm * (size.height - 20));
      if (i == 0) {
        path.moveTo(x, y);
        fillPath.moveTo(x, size.height);
        fillPath.lineTo(x, y);
      } else {
        path.lineTo(x, y);
        fillPath.lineTo(x, y);
      }
    }
    fillPath.lineTo(size.width, size.height);
    fillPath.close();

    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [color.withOpacity(0.32), color.withOpacity(0.02)],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));
    canvas.drawPath(fillPath, fillPaint);

    final linePaint = Paint()
      ..color = color
      ..strokeWidth = 2.4
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(path, linePaint);

    // Highlight last point
    final lastX = (points.length - 1) * stepX;
    final lastNorm = (points.last - minV) / range;
    final lastY = size.height - 10 - (lastNorm * (size.height - 20));
    canvas.drawCircle(Offset(lastX, lastY), 4.5, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _PriceChartPainter oldDelegate) =>
      oldDelegate.points != points || oldDelegate.color != color;
}

/// Modal Sheet: Trending Right Now, DLC Deals & PC Bundles
Future<void> showTrendingHubSheet({
  required BuildContext context,
  required List<String> vaultTitles,
  required Future<void> Function(String title, String id, String? thumb, double? price)
      onAddWatchlist,
  required void Function(String url) onOpenUrl,
}) async {
  await showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _TrendingHubModal(
      vaultTitles: vaultTitles,
      onAddWatchlist: onAddWatchlist,
      onOpenUrl: onOpenUrl,
    ),
  );
}

class _TrendingHubModal extends StatefulWidget {
  final List<String> vaultTitles;
  final Future<void> Function(String title, String id, String? thumb, double? price)
      onAddWatchlist;
  final void Function(String url) onOpenUrl;

  const _TrendingHubModal({
    required this.vaultTitles,
    required this.onAddWatchlist,
    required this.onOpenUrl,
  });

  @override
  State<_TrendingHubModal> createState() => _TrendingHubModalState();
}

class _TrendingHubModalState extends State<_TrendingHubModal> {
  String _tab = 'most_played';
  bool _loading = true;
  List<TrendingGame> _items = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final svc = TrendingService.instance;
    List<TrendingGame> res = const [];
    switch (_tab) {
      case 'most_played':
        res = await svc.fetchMostPlayed();
        break;
      case 'top_sellers':
        res = await svc.fetchTopSellers();
        break;
      case 'f2p':
        res = await svc.fetchTrendingF2P();
        break;
      case 'dlc':
        res = await svc.fetchDlcDeals(widget.vaultTitles);
        break;
      case 'bundles':
        res = await svc.fetchPcBundles();
        break;
    }
    if (!mounted) return;
    setState(() {
      _items = res;
      _loading = false;
    });
  }

  String _fmt(double? usd) {
    if (usd == null) return 'Check Store';
    if (usd <= 0.001) return 'FREE';
    return CurrencyService.instance.formatUsd(usd);
  }

  void _showChartDialog(TrendingGame item) {
    final pts = TrendingService.instance.buildPriceHistoryPoints(
      item.normalPriceUsd ?? (item.salePriceUsd ?? 10.0),
      item.salePriceUsd ?? 0.0,
    );
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(item.title, maxLines: 2, overflow: TextOverflow.ellipsis),
        content: SizedBox(
          width: 320,
          child: PriceHistoryChartWidget(
            points: pts,
            accent: Theme.of(context).colorScheme.primary,
            formatPrice: (v) => CurrencyService.instance.formatUsd(v),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(context);
              widget.onOpenUrl(item.storeUrl);
            },
            child: const Text('Open Store'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final g = GlassColors(Theme.of(context).brightness == Brightness.dark);
    final accent = Theme.of(context).colorScheme.primary;
    final tabs = const [
      ('most_played', 'Most Played'),
      ('top_sellers', 'Top Sellers'),
      ('f2p', 'Trending F2P'),
      ('dlc', 'DLC Deals'),
      ('bundles', 'PC Bundles'),
    ];

    return DraggableScrollableSheet(
      initialChildSize: 0.88,
      minChildSize: 0.55,
      maxChildSize: 0.96,
      builder: (_, scrollCtrl) => Container(
        decoration: BoxDecoration(
          color: g.isDark ? const Color(0xFF0E1118) : const Color(0xFFF4F6FA),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: Column(
          children: [
            const SizedBox(height: 10),
            Container(
              width: 42,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.grey.withOpacity(0.4),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 8),
              child: Row(
                children: [
                  Icon(Icons.local_fire_department_rounded, color: accent),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'Trending, DLC & Bundles',
                      style:
                          TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.refresh_rounded),
                    onPressed: _load,
                  ),
                ],
              ),
            ),
            SizedBox(
              height: 42,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: tabs.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (_, i) {
                  final (key, label) = tabs[i];
                  final selected = _tab == key;
                  return ChoiceChip(
                    label: Text(label),
                    selected: selected,
                    onSelected: (_) {
                      if (_tab != key) {
                        setState(() => _tab = key);
                        _load();
                      }
                    },
                  );
                },
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _items.isEmpty
                      ? const Center(
                          child: Text('No live items right now. Pull to refresh.'),
                        )
                      : ListView.builder(
                          controller: scrollCtrl,
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
                          itemCount: _items.length,
                          itemBuilder: (_, i) {
                            final item = _items[i];
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: GlassCard(
                                child: Padding(
                                  padding: const EdgeInsets.all(12),
                                  child: Row(
                                    children: [
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(10),
                                        child: item.thumbUrl != null &&
                                                item.thumbUrl!.isNotEmpty
                                            ? Image.network(
                                                item.thumbUrl!,
                                                width: 84,
                                                height: 52,
                                                fit: BoxFit.cover,
                                                errorBuilder: (_, __, ___) =>
                                                    Container(
                                                  width: 84,
                                                  height: 52,
                                                  color: accent.withOpacity(0.15),
                                                  child: const Icon(
                                                      Icons.sports_esports),
                                                ),
                                              )
                                            : Container(
                                                width: 84,
                                                height: 52,
                                                color: accent.withOpacity(0.15),
                                                child: const Icon(
                                                    Icons.sports_esports),
                                              ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              item.rank != null
                                                  ? '#${item.rank}  ${item.title}'
                                                  : item.title,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w700,
                                                fontSize: 14,
                                              ),
                                            ),
                                            const SizedBox(height: 4),
                                            Wrap(
                                              spacing: 6,
                                              runSpacing: 4,
                                              children: [
                                                Text(
                                                  _fmt(item.salePriceUsd),
                                                  style: TextStyle(
                                                    color: accent,
                                                    fontWeight: FontWeight.w800,
                                                    fontSize: 12.5,
                                                  ),
                                                ),
                                                if (item.savingsPercent > 0)
                                                  Text(
                                                    '-${item.savingsPercent}%',
                                                    style: const TextStyle(
                                                      color: Colors.greenAccent,
                                                      fontWeight: FontWeight.w700,
                                                      fontSize: 12,
                                                    ),
                                                  ),
                                                if (item.currentPlayers != null)
                                                  Text(
                                                    '• ${(item.currentPlayers! / 1000).toStringAsFixed(1)}k playing',
                                                    style: const TextStyle(
                                                        fontSize: 11.5),
                                                  ),
                                                if (item.subscriptionBadge !=
                                                    null)
                                                  Container(
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                        horizontal: 6,
                                                        vertical: 2),
                                                    decoration: BoxDecoration(
                                                      color: Colors.teal
                                                          .withOpacity(0.22),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              6),
                                                    ),
                                                    child: Text(
                                                      item.subscriptionBadge!,
                                                      style: const TextStyle(
                                                          fontSize: 10.5,
                                                          fontWeight:
                                                              FontWeight.w700),
                                                    ),
                                                  ),
                                                if (item.isVaultDlcMatch)
                                                  Container(
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                        horizontal: 6,
                                                        vertical: 2),
                                                    decoration: BoxDecoration(
                                                      color: Colors.amber
                                                          .withOpacity(0.25),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              6),
                                                    ),
                                                    child: const Text(
                                                      'Vault DLC Match',
                                                      style: TextStyle(
                                                          fontSize: 10.5,
                                                          fontWeight:
                                                              FontWeight.w700),
                                                    ),
                                                  ),
                                              ],
                                            ),
                                          ],
                                        ),
                                      ),
                                      Column(
                                        children: [
                                          IconButton(
                                            tooltip: 'Price Chart',
                                            icon: const Icon(
                                                Icons.show_chart_rounded,
                                                size: 20),
                                            onPressed: () =>
                                                _showChartDialog(item),
                                          ),
                                          IconButton(
                                            tooltip: 'Add to Watchlist',
                                            icon: const Icon(
                                                Icons.bookmark_add_outlined,
                                                size: 20),
                                            onPressed: () async {
                                              await widget.onAddWatchlist(
                                                item.title,
                                                item.id,
                                                item.thumbUrl,
                                                item.salePriceUsd,
                                              );
                                            },
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Modal Sheet: Play Session Journal & Hours-to-Beat Estimator
Future<void> showPlaySessionJournalSheet({
  required BuildContext context,
  required List<FreeGame> vaultGames,
}) async {
  await showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _PlayJournalModal(vaultGames: vaultGames),
  );
}

class _PlayJournalModal extends StatefulWidget {
  final List<FreeGame> vaultGames;
  const _PlayJournalModal({required this.vaultGames});

  @override
  State<_PlayJournalModal> createState() => _PlayJournalModalState();
}

class _PlayJournalModalState extends State<_PlayJournalModal> {
  List<PlaySession> _sessions = const [];
  bool _shortOnly = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final s = await V9StorageService.instance.getSessions();
    if (!mounted) return;
    setState(() => _sessions = s);
  }

  Future<void> _addSessionDialog() async {
    final titleCtrl = TextEditingController(
      text: widget.vaultGames.isNotEmpty ? widget.vaultGames.first.title : '',
    );
    final minCtrl = TextEditingController(text: '60');
    final noteCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Log Play Session'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: titleCtrl,
              decoration: const InputDecoration(labelText: 'Game Title'),
            ),
            TextField(
              controller: minCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Minutes Played'),
            ),
            TextField(
              controller: noteCtrl,
              decoration: const InputDecoration(labelText: 'Quick Note (optional)'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (ok == true && titleCtrl.text.trim().isNotEmpty) {
      await V9StorageService.instance.addSession(PlaySession(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        gameTitle: titleCtrl.text.trim(),
        minutes: int.tryParse(minCtrl.text.trim()) ?? 60,
        date: DateTime.now(),
        note: noteCtrl.text.trim(),
      ));
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final g = GlassColors(Theme.of(context).brightness == Brightness.dark);
    final totalMins = _sessions.fold<int>(0, (acc, s) => acc + s.minutes);
    final unplayedCount = widget.vaultGames
        .where((e) => e.backlogStatus.toLowerCase() == 'unplayed')
        .length;
    final estHoursToBeat = unplayedCount * 12;

    return DraggableScrollableSheet(
      initialChildSize: 0.78,
      minChildSize: 0.45,
      maxChildSize: 0.94,
      builder: (_, ctrl) => Container(
        decoration: BoxDecoration(
          color: g.isDark ? const Color(0xFF0E1118) : const Color(0xFFF4F6FA),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        ),
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.timer_outlined),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Play Session Journal',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                  ),
                ),
                FilledButton.icon(
                  onPressed: _addSessionDialog,
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Log'),
                ),
              ],
            ),
            const SizedBox(height: 10),
            GlassCard(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    Column(
                      children: [
                        Text(
                          '${(totalMins / 60).toStringAsFixed(1)}h',
                          style: const TextStyle(
                              fontSize: 18, fontWeight: FontWeight.w800),
                        ),
                        const Text('Logged', style: TextStyle(fontSize: 11.5)),
                      ],
                    ),
                    Column(
                      children: [
                        Text(
                          '~${estHoursToBeat}h',
                          style: const TextStyle(
                              fontSize: 18, fontWeight: FontWeight.w800),
                        ),
                        const Text('Est. Backlog',
                            style: TextStyle(fontSize: 11.5)),
                      ],
                    ),
                    FilterChip(
                      label: const Text('Short (<10h)'),
                      selected: _shortOnly,
                      onSelected: (v) => setState(() => _shortOnly = v),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: _sessions.isEmpty
                  ? const Center(
                      child: Text(
                          'No play sessions logged yet. Tap Log to track your gaming time.'),
                    )
                  : ListView.builder(
                      controller: ctrl,
                      itemCount: _sessions.length,
                      itemBuilder: (_, i) {
                        final s = _sessions[i];
                        return ListTile(
                          leading: const Icon(Icons.sports_esports_outlined),
                          title: Text(s.gameTitle,
                              style:
                                  const TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: Text(
                            '${s.minutes} min${s.note.isNotEmpty ? ' • ${s.note}' : ''}',
                          ),
                          trailing: IconButton(
                            icon: const Icon(Icons.delete_outline, size: 20),
                            onPressed: () async {
                              await V9StorageService.instance
                                  .deleteSession(s.id);
                              await _load();
                            },
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Modal Sheet: 30-Day Recycle Bin
Future<void> showRecycleBinSheet({
  required BuildContext context,
  required Future<void> Function(RecycleBinItem item) onRestore,
}) async {
  await showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _RecycleBinModal(onRestore: onRestore),
  );
}

class _RecycleBinModal extends StatefulWidget {
  final Future<void> Function(RecycleBinItem item) onRestore;
  const _RecycleBinModal({required this.onRestore});

  @override
  State<_RecycleBinModal> createState() => _RecycleBinModalState();
}

class _RecycleBinModalState extends State<_RecycleBinModal> {
  List<RecycleBinItem> _items = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final res = await V9StorageService.instance.getRecycleBin();
    if (!mounted) return;
    setState(() => _items = res);
  }

  @override
  Widget build(BuildContext context) {
    final g = GlassColors(Theme.of(context).brightness == Brightness.dark);
    return Container(
      height: MediaQuery.of(context).size.height * 0.65,
      decoration: BoxDecoration(
        color: g.isDark ? const Color(0xFF0E1118) : const Color(0xFFF4F6FA),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.restore_from_trash_rounded),
              SizedBox(width: 8),
              Text(
                '30-Day Recycle Bin',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Expanded(
            child: _items.isEmpty
                ? const Center(
                    child: Text('Recycle Bin is empty. Deleted items stay here for 30 days.'),
                  )
                : ListView.builder(
                    itemCount: _items.length,
                    itemBuilder: (_, i) {
                      final it = _items[i];
                      return ListTile(
                        title: Text(it.title,
                            style:
                                const TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: Text('${it.itemType.toUpperCase()} • ${it.platform}'),
                        trailing: FilledButton.tonal(
                          onPressed: () async {
                            await widget.onRestore(it);
                            await V9StorageService.instance
                                .removeFromRecycleBin(it.id);
                            await _load();
                          },
                          child: const Text('Restore'),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

/// Settings Section for LootDrop v9.0 Controls
class V9SettingsSection extends StatefulWidget {
  final VoidCallback onOpenRecycleBin;
  final Future<void> Function(String profile) onImportSteamWishlist;

  const V9SettingsSection({
    super.key,
    required this.onOpenRecycleBin,
    required this.onImportSteamWishlist,
  });

  @override
  State<V9SettingsSection> createState() => _V9SettingsSectionState();
}

class _V9SettingsSectionState extends State<V9SettingsSection> {
  bool _quietEnabled = false;
  int _quietStart = 23;
  int _quietEnd = 8;
  bool _assistedClaim = false;
  bool _analytics = false;
  String _donateUrl = 'https://github.com/sponsors/mohammedptl713-source';
  String _upiId = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final s = V9StorageService.instance;
    final q = await s.isQuietHoursEnabled();
    final qs = await s.getQuietStartHour();
    final qe = await s.getQuietEndHour();
    final ac = await s.isAssistedClaimEnabled();
    final an = await s.isAnalyticsEnabled();
    final du = await s.getDonateUrl();
    final upi = await s.getUpiId();
    if (!mounted) return;
    setState(() {
      _quietEnabled = q;
      _quietStart = qs;
      _quietEnd = qe;
      _assistedClaim = ac;
      _analytics = an;
      _donateUrl = du;
      _upiId = upi;
    });
  }

  Future<void> _promptSteamWishlist() async {
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Import Steam Wishlist'),
        content: TextField(
          controller: ctrl,
          decoration: const InputDecoration(
            labelText: 'Public Steam ID or Profile URL',
            hintText: 'e.g. 76561198... or vanity name',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Import'),
          ),
        ],
      ),
    );
    if (ok == true && ctrl.text.trim().isNotEmpty) {
      await widget.onImportSteamWishlist(ctrl.text.trim());
    }
  }

  Future<void> _promptSupportConfig() async {
    final urlCtrl = TextEditingController(text: _donateUrl);
    final upiCtrl = TextEditingController(text: _upiId);
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Support / Donate Links'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: urlCtrl,
              decoration: const InputDecoration(
                labelText: 'GitHub Sponsors / Ko-fi URL',
              ),
            ),
            TextField(
              controller: upiCtrl,
              decoration: const InputDecoration(
                labelText: 'UPI ID (optional, e.g. name@upi)',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await V9StorageService.instance.setSupportConfig(
        donateUrl: urlCtrl.text,
        upiId: upiCtrl.text,
      );
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.only(bottom: 8),
          child: Text(
            'LootDrop v9.0 Power Controls',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
        ),
        GlassCard(
          child: Column(
            children: [
              SwitchListTile(
                secondary: const Icon(Icons.bedtime_outlined),
                title: const Text('Notification Quiet Hours'),
                subtitle: Text(
                    'Mute drop alerts from $_quietStart:00 to $_quietEnd:00'),
                value: _quietEnabled,
                onChanged: (v) async {
                  setState(() => _quietEnabled = v);
                  await V9StorageService.instance.setQuietHours(
                    enabled: v,
                    startHour: _quietStart,
                    endHour: _quietEnd,
                  );
                },
              ),
              if (!UpdateService.isPlayStoreBuild)
                SwitchListTile(
                  secondary: const Icon(Icons.bolt_rounded),
                  title: const Text('Assisted 1-Tap Claim (Opt-In)'),
                  subtitle: const Text(
                      'Verifies ₹0/Free total & assists claim click; pauses on CAPTCHA'),
                  value: _assistedClaim,
                  onChanged: (v) async {
                    setState(() => _assistedClaim = v);
                    await V9StorageService.instance.setAssistedClaimEnabled(v);
                  },
                ),
              ListTile(
                leading: const Icon(Icons.cloud_download_outlined),
                title: const Text('Import Steam Wishlist'),
                subtitle: const Text('Pull public Steam Wishlist into Price-Watch'),
                trailing: const Icon(Icons.chevron_right),
                onTap: _promptSteamWishlist,
              ),
              ListTile(
                leading: const Icon(Icons.restore_from_trash_outlined),
                title: const Text('30-Day Recycle Bin'),
                subtitle: const Text('Restore recently removed Vault or Watchlist items'),
                trailing: const Icon(Icons.chevron_right),
                onTap: widget.onOpenRecycleBin,
              ),
              SwitchListTile(
                secondary: const Icon(Icons.insights_outlined),
                title: const Text('Privacy-First Usage Counter'),
                subtitle: const Text('Opt-in anonymous app-open & version count only'),
                value: _analytics,
                onChanged: (v) async {
                  setState(() => _analytics = v);
                  await V9StorageService.instance.setAnalyticsEnabled(v);
                },
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.favorite_outline_rounded),
                title: const Text('Support LootDrop / Donate'),
                subtitle: Text(_upiId.isNotEmpty
                    ? 'UPI: $_upiId • Tap to copy or open Sponsors'
                    : 'GitHub Sponsors / Ko-fi • Tap to open'),
                trailing: IconButton(
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  onPressed: _promptSupportConfig,
                ),
                onTap: () {
                  if (_upiId.isNotEmpty) {
                    Clipboard.setData(ClipboardData(text: _upiId));
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('Copied UPI ID: $_upiId')),
                    );
                  } else if (_donateUrl.isNotEmpty) {
                    WidgetBridge.openExternalUrl(_donateUrl);
                  }
                },
              ),
              ListTile(
                leading: const Icon(Icons.bug_report_outlined),
                title: const Text('Report a Bug / Request Feature'),
                subtitle: const Text('Open GitHub Issues'),
                trailing: const Icon(Icons.open_in_new, size: 18),
                onTap: () => WidgetBridge.openExternalUrl(
                  'https://github.com/mohammedptl713-source/free-game-claimer/issues/new',
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
      ],
    );
  }
}
