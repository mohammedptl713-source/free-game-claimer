import 'dart:convert';
import 'package:http/http.dart' as http;

import 'database_service.dart';
import 'update_service.dart';
import '../models/free_game.dart';

class PlaySession {
  final String id;
  final String gameTitle;
  final int minutes;
  final DateTime date;
  final String note;

  const PlaySession({
    required this.id,
    required this.gameTitle,
    required this.minutes,
    required this.date,
    this.note = '',
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'gameTitle': gameTitle,
        'minutes': minutes,
        'date': date.toIso8601String(),
        'note': note,
      };

  factory PlaySession.fromJson(Map<String, dynamic> m) => PlaySession(
        id: (m['id'] ?? '').toString(),
        gameTitle: (m['gameTitle'] ?? 'Unknown Game').toString(),
        minutes: (m['minutes'] as num?)?.toInt() ?? 30,
        date: DateTime.tryParse((m['date'] ?? '').toString()) ?? DateTime.now(),
        note: (m['note'] ?? '').toString(),
      );
}

class RecycleBinItem {
  final String id;
  final String title;
  final String itemType; // 'watchlist' or 'vault'
  final String platform;
  final DateTime deletedAt;
  final Map<String, dynamic> payload;

  const RecycleBinItem({
    required this.id,
    required this.title,
    required this.itemType,
    required this.platform,
    required this.deletedAt,
    required this.payload,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'itemType': itemType,
        'platform': platform,
        'deletedAt': deletedAt.toIso8601String(),
        'payload': payload,
      };

  factory RecycleBinItem.fromJson(Map<String, dynamic> m) => RecycleBinItem(
        id: (m['id'] ?? '').toString(),
        title: (m['title'] ?? 'Item').toString(),
        itemType: (m['itemType'] ?? 'watchlist').toString(),
        platform: (m['platform'] ?? 'Steam').toString(),
        deletedAt:
            DateTime.tryParse((m['deletedAt'] ?? '').toString()) ?? DateTime.now(),
        payload: Map<String, dynamic>.from(m['payload'] as Map? ?? {}),
      );
}

class V9StorageService {
  V9StorageService._();
  static final V9StorageService instance = V9StorageService._();

  final _db = DatabaseService.instance;

  // --- Play Session Journal ---
  Future<List<PlaySession>> getSessions() async {
    final raw = await _db.getSetting('v9_play_sessions');
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List;
      return list
          .map((e) => PlaySession.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList()
        ..sort((a, b) => b.date.compareTo(a.date));
    } catch (_) {
      return [];
    }
  }

  Future<void> addSession(PlaySession session) async {
    final all = await getSessions();
    all.insert(0, session);
    await _db.setSetting(
      'v9_play_sessions',
      jsonEncode(all.map((e) => e.toJson()).toList()),
    );
  }

  Future<void> deleteSession(String id) async {
    final all = await getSessions();
    all.removeWhere((e) => e.id == id);
    await _db.setSetting(
      'v9_play_sessions',
      jsonEncode(all.map((e) => e.toJson()).toList()),
    );
  }

  // --- 30-Day Recycle Bin ---
  Future<List<RecycleBinItem>> getRecycleBin() async {
    final raw = await _db.getSetting('v9_recycle_bin');
    if (raw == null || raw.isEmpty) return [];
    try {
      final cutoff = DateTime.now().subtract(const Duration(days: 30));
      final list = (jsonDecode(raw) as List)
          .map((e) => RecycleBinItem.fromJson(Map<String, dynamic>.from(e as Map)))
          .where((e) => e.deletedAt.isAfter(cutoff))
          .toList()
        ..sort((a, b) => b.deletedAt.compareTo(a.deletedAt));
      return list;
    } catch (_) {
      return [];
    }
  }

  Future<void> addToRecycleBin(RecycleBinItem item) async {
    final all = await getRecycleBin();
    all.insert(0, item);
    await _db.setSetting(
      'v9_recycle_bin',
      jsonEncode(all.map((e) => e.toJson()).toList()),
    );
  }

  Future<void> removeFromRecycleBin(String id) async {
    final all = await getRecycleBin();
    all.removeWhere((e) => e.id == id);
    await _db.setSetting(
      'v9_recycle_bin',
      jsonEncode(all.map((e) => e.toJson()).toList()),
    );
  }

  // --- Notification Quiet Hours ---
  Future<bool> isQuietHoursEnabled() async =>
      (await _db.getSetting('v9_quiet_enabled')) == '1';

  Future<int> getQuietStartHour() async =>
      int.tryParse((await _db.getSetting('v9_quiet_start')) ?? '23') ?? 23;

  Future<int> getQuietEndHour() async =>
      int.tryParse((await _db.getSetting('v9_quiet_end')) ?? '8') ?? 8;

  Future<void> setQuietHours({
    required bool enabled,
    required int startHour,
    required int endHour,
  }) async {
    await _db.setSetting('v9_quiet_enabled', enabled ? '1' : '0');
    await _db.setSetting('v9_quiet_start', startHour.toString());
    await _db.setSetting('v9_quiet_end', endHour.toString());
  }

  Future<bool> isCurrentlyQuietHours() async {
    if (!await isQuietHoursEnabled()) return false;
    final start = await getQuietStartHour();
    final end = await getQuietEndHour();
    final nowHour = DateTime.now().hour;
    if (start == end) return false;
    if (start > end) {
      return nowHour >= start || nowHour < end;
    }
    return nowHour >= start && nowHour < end;
  }

  // --- Opt-In Assisted 1-Tap Claim (GitHub APK only) ---
  Future<bool> isAssistedClaimEnabled() async {
    if (UpdateService.isPlayStoreBuild) return false;
    return (await _db.getSetting('v9_assisted_claim')) == '1';
  }

  Future<void> setAssistedClaimEnabled(bool enabled) async {
    if (UpdateService.isPlayStoreBuild) return;
    await _db.setSetting('v9_assisted_claim', enabled ? '1' : '0');
  }

  // --- Support / Donate & Privacy-First Usage Counter ---
  Future<String> getDonateUrl() async =>
      (await _db.getSetting('v9_donate_url')) ??
      'https://github.com/sponsors/mohammedptl713-source';

  Future<String> getUpiId() async =>
      (await _db.getSetting('v9_upi_id')) ?? '';

  Future<void> setSupportConfig({
    required String donateUrl,
    required String upiId,
  }) async {
    await _db.setSetting('v9_donate_url', donateUrl.trim());
    await _db.setSetting('v9_upi_id', upiId.trim());
  }

  Future<bool> isAnalyticsEnabled() async =>
      (await _db.getSetting('v9_analytics_enabled')) == '1';

  Future<void> setAnalyticsEnabled(bool enabled) async =>
      _db.setSetting('v9_analytics_enabled', enabled ? '1' : '0');

  // --- 1-Tap Steam Wishlist Auto-Import ---
  Future<int> importSteamWishlist(String profileInput) async {
    final cleaned = profileInput.trim();
    if (cleaned.isEmpty) return 0;

    final idOrVanity = cleaned
        .replaceAll(RegExp(r'^https?://steamcommunity\.com/(id|profiles)/'), '')
        .split('/')
        .first;

    final Uri uri = RegExp(r'^\d{17}$').hasMatch(idOrVanity)
        ? Uri.parse(
            'https://store.steampowered.com/wishlist/profiles/$idOrVanity/wishlistdata/?p=0')
        : Uri.parse(
            'https://store.steampowered.com/wishlist/id/$idOrVanity/wishlistdata/?p=0');

    try {
      final resp = await http.get(uri, headers: {
        'User-Agent': 'LootDrop/9.0 (Android)',
      }).timeout(const Duration(seconds: 12));
      if (resp.statusCode != 200) return 0;
      final decoded = jsonDecode(resp.body);
      if (decoded is! Map<String, dynamic>) return 0;

      int imported = 0;
      for (final entry in decoded.entries) {
        final appId = entry.key;
        final data = entry.value;
        if (data is! Map) continue;
        final name = (data['name'] ?? '').toString().trim();
        if (name.isEmpty) continue;
        final item = WatchlistItem(
          gameId: 'steam_wl_$appId',
          title: name,
          targetPrice: 5.0,
          currentPrice: null,
          thumbUrl:
              'https://cdn.akamai.steamstatic.com/steam/apps/$appId/header.jpg',
          dealId: null,
          updatedAt: DateTime.now(),
        );
        await _db.upsertWatchlistItem(item);
        imported++;
        if (imported >= 40) break;
      }
      return imported;
    } catch (_) {
      return 0;
    }
  }
}
