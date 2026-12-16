import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import '../models/free_game.dart';

class DatabaseService {
  DatabaseService._();
  static final DatabaseService instance = DatabaseService._();

  Database? _db;

  Future<void> init() async {
    if (_db != null) return;

    final dir = await getApplicationSupportDirectory();
    await dir.create(recursive: true);
    final dbPath = p.join(dir.path, 'free_game_claimer.db');

    _db = await openDatabase(
      dbPath,
      version: 7,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE games (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            platform TEXT NOT NULL,
            external_id TEXT NOT NULL,
            title TEXT NOT NULL,
            description TEXT,
            store_url TEXT NOT NULL,
            image_url TEXT,
            original_price TEXT,
            is_upcoming INTEGER NOT NULL DEFAULT 0,
            is_bookmarked INTEGER NOT NULL DEFAULT 0,
            is_free_weekend INTEGER NOT NULL DEFAULT 0,
            starts_at TEXT,
            expires_at TEXT,
            status TEXT NOT NULL DEFAULT 'pending',
            discovered_at TEXT NOT NULL,
            claimed_at TEXT,
            play_status TEXT NOT NULL DEFAULT 'unplayed',
            user_rating INTEGER NOT NULL DEFAULT 0,
            user_note TEXT NOT NULL DEFAULT '',
            collection_tag TEXT NOT NULL DEFAULT '',
            playtime_hours REAL NOT NULL DEFAULT 0,
            estimated_hours INTEGER NOT NULL DEFAULT 0,
            is_deleted INTEGER NOT NULL DEFAULT 0,
            UNIQUE(platform, external_id)
          )
        ''');
        await db.execute('''
          CREATE TABLE settings (
            key TEXT PRIMARY KEY,
            value TEXT NOT NULL
          )
        ''');
        await db.execute('''
          CREATE TABLE watchlist (
            game_id TEXT PRIMARY KEY,
            title TEXT NOT NULL,
            thumb_url TEXT,
            target_price REAL NOT NULL,
            current_price REAL,
            deal_id TEXT,
            updated_at TEXT
          )
        ''');
        await db.execute('''
          CREATE TABLE play_sessions (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            game_key TEXT NOT NULL,
            game_title TEXT NOT NULL,
            hours REAL NOT NULL,
            note TEXT NOT NULL DEFAULT '',
            played_at TEXT NOT NULL
          )
        ''');
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await db.execute('ALTER TABLE games ADD COLUMN original_price TEXT');
          await db.execute(
              'ALTER TABLE games ADD COLUMN is_upcoming INTEGER NOT NULL DEFAULT 0');
          await db.execute('ALTER TABLE games ADD COLUMN starts_at TEXT');
          await db.execute('''
            CREATE TABLE IF NOT EXISTS settings (
              key TEXT PRIMARY KEY,
              value TEXT NOT NULL
            )
          ''');
        }
        if (oldVersion < 3) {
          await db.execute(
              'ALTER TABLE games ADD COLUMN is_bookmarked INTEGER NOT NULL DEFAULT 0');
        }
        if (oldVersion < 4) {
          await db.execute(
              'ALTER TABLE games ADD COLUMN is_free_weekend INTEGER NOT NULL DEFAULT 0');
          await db.execute('''
            CREATE TABLE IF NOT EXISTS watchlist (
              game_id TEXT PRIMARY KEY,
              title TEXT NOT NULL,
              thumb_url TEXT,
              target_price REAL NOT NULL,
              current_price REAL,
              deal_id TEXT,
              updated_at TEXT
            )
          ''');
        }
        if (oldVersion < 5) {
          await db.execute(
              "ALTER TABLE games ADD COLUMN play_status TEXT NOT NULL DEFAULT 'unplayed'");
          await db.execute(
              'ALTER TABLE games ADD COLUMN user_rating INTEGER NOT NULL DEFAULT 0');
          await db.execute(
              "ALTER TABLE games ADD COLUMN user_note TEXT NOT NULL DEFAULT ''");
        }
        if (oldVersion < 6) {
          await db.execute(
              "ALTER TABLE games ADD COLUMN collection_tag TEXT NOT NULL DEFAULT ''");
        }
        if (oldVersion < 7) {
          await db.execute(
              'ALTER TABLE games ADD COLUMN playtime_hours REAL NOT NULL DEFAULT 0');
          await db.execute(
              'ALTER TABLE games ADD COLUMN estimated_hours INTEGER NOT NULL DEFAULT 0');
          await db.execute(
              'ALTER TABLE games ADD COLUMN is_deleted INTEGER NOT NULL DEFAULT 0');
          await db.execute('''
            CREATE TABLE IF NOT EXISTS play_sessions (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              game_key TEXT NOT NULL,
              game_title TEXT NOT NULL,
              hours REAL NOT NULL,
              note TEXT NOT NULL DEFAULT '',
              played_at TEXT NOT NULL
            )
          ''');
        }
      },
    );
  }

  Database get _database {
    final db = _db;
    if (db == null) {
      throw StateError('DatabaseService.init() must be called before use.');
    }
    return db;
  }

  Future<String> getSetting(String key, String defaultValue) async {
    final rows = await _database.query(
      'settings',
      where: 'key = ?',
      whereArgs: [key],
      limit: 1,
    );
    if (rows.isEmpty) return defaultValue;
    return rows.first['value'] as String;
  }

  Future<void> setSetting(String key, String value) async {
    await _database.insert(
      'settings',
      {'key': key, 'value': value},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<FreeGame>> upsertDiscoveredGames(List<FreeGame> discovered) async {
    final newlyAdded = <FreeGame>[];

    for (final game in discovered) {
      final existing = await _database.query(
        'games',
        where: 'platform = ? AND external_id = ?',
        whereArgs: [game.platform.name, game.externalId],
        limit: 1,
      );

      if (existing.isEmpty) {
        final id = await _database.insert(
          'games',
          game.toMap(),
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
        if (id > 0 && !game.isUpcoming) {
          newlyAdded.add(game.copyWith(id: id));
        }
      } else {
        await _database.update(
          'games',
          {
            'is_upcoming': game.isUpcoming ? 1 : 0,
            'is_free_weekend': game.isFreeWeekend ? 1 : 0,
            if (game.originalPrice != null) 'original_price': game.originalPrice,
            if (game.startsAt != null)
              'starts_at': game.startsAt!.toIso8601String(),
            if (game.expiresAt != null)
              'expires_at': game.expiresAt!.toIso8601String(),
            if (game.imageUrl != null) 'image_url': game.imageUrl,
            if (game.description.isNotEmpty) 'description': game.description,
          },
          where: 'platform = ? AND external_id = ?',
          whereArgs: [game.platform.name, game.externalId],
        );
      }
    }

    return newlyAdded;
  }

  Future<List<FreeGame>> getAllGames() async {
    final rows = await _database.query(
      'games',
      where: 'is_deleted = 0',
      orderBy:
          "is_upcoming ASC, CASE status WHEN 'pending' THEN 0 WHEN 'captchaRequired' THEN 1 WHEN 'failed' THEN 2 ELSE 3 END, discovered_at DESC",
    );
    return rows.map(FreeGame.fromMap).toList();
  }

  Future<List<FreeGame>> getDeletedGames() async {
    final rows = await _database.query(
      'games',
      where: 'is_deleted = 1',
      orderBy: 'discovered_at DESC',
    );
    return rows.map(FreeGame.fromMap).toList();
  }

  Future<void> setGameDeleted({
    required StorePlatform platform,
    required String externalId,
    required bool deleted,
  }) async {
    await _database.update(
      'games',
      {'is_deleted': deleted ? 1 : 0},
      where: 'platform = ? AND external_id = ?',
      whereArgs: [platform.name, externalId],
    );
  }

  Future<void> updatePlaytime({
    required StorePlatform platform,
    required String externalId,
    required double playtimeHours,
    int? estimatedHours,
  }) async {
    await _database.update(
      'games',
      {
        'playtime_hours': playtimeHours,
        if (estimatedHours != null) 'estimated_hours': estimatedHours,
      },
      where: 'platform = ? AND external_id = ?',
      whereArgs: [platform.name, externalId],
    );
  }

  Future<void> addPlaySession(PlaySession session) async {
    await _database.insert('play_sessions', session.toMap());
  }

  Future<List<PlaySession>> getPlaySessions({String? gameKey}) async {
    final rows = await _database.query(
      'play_sessions',
      where: gameKey != null ? 'game_key = ?' : null,
      whereArgs: gameKey != null ? [gameKey] : null,
      orderBy: 'played_at DESC',
      limit: 50,
    );
    return rows.map(PlaySession.fromMap).toList();
  }

  Future<void> updateClaimStatus({
    required StorePlatform platform,
    required String externalId,
    required ClaimStatus status,
  }) async {
    await _database.update(
      'games',
      {
        'status': status.name,
        'claimed_at':
            status == ClaimStatus.claimed ? DateTime.now().toIso8601String() : null,
      },
      where: 'platform = ? AND external_id = ?',
      whereArgs: [platform.name, externalId],
    );
  }

  Future<void> toggleBookmark({
    required StorePlatform platform,
    required String externalId,
    required bool isBookmarked,
  }) async {
    await _database.update(
      'games',
      {'is_bookmarked': isBookmarked ? 1 : 0},
      where: 'platform = ? AND external_id = ?',
      whereArgs: [platform.name, externalId],
    );
  }

  Future<void> updateBacklogInfo({
    required StorePlatform platform,
    required String externalId,
    required PlayStatus playStatus,
    required int userRating,
    required String userNote,
    String collectionTag = '',
  }) async {
    await _database.update(
      'games',
      {
        'play_status': playStatus.name,
        'user_rating': userRating.clamp(0, 5),
        'user_note': userNote.trim(),
        'collection_tag': collectionTag.trim(),
      },
      where: 'platform = ? AND external_id = ?',
      whereArgs: [platform.name, externalId],
    );
  }

  Future<String> exportVaultCsv() async {
    final all = await getAllGames();
    final claimed = all.where((g) => g.status == ClaimStatus.claimed).toList();
    String esc(String s) => '"${s.replaceAll('"', '""')}"';
    final buf = StringBuffer(
      'Title,Platform,PlayStatus,Collection,Rating,OriginalPrice,ClaimedAt,Note,StoreURL\n',
    );
    for (final g in claimed) {
      buf.writeln([
        esc(g.title),
        esc(g.platform.label),
        esc(g.playStatus.label),
        esc(g.collectionTag),
        g.userRating.toString(),
        esc(g.originalPrice ?? ''),
        esc(g.claimedAt?.toIso8601String() ?? ''),
        esc(g.userNote),
        esc(g.storeUrl),
      ].join(','));
    }
    return buf.toString();
  }

  // Watchlist CRUD
  Future<List<WatchlistItem>> getWatchlist() async {
    final rows = await _database.query('watchlist', orderBy: 'updated_at DESC');
    return rows.map(WatchlistItem.fromMap).toList();
  }

  Future<void> upsertWatchlistItem(WatchlistItem item) async {
    await _database.insert(
      'watchlist',
      item.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> removeWatchlistItem(String gameId) async {
    await _database.delete('watchlist', where: 'game_id = ?', whereArgs: [gameId]);
  }

  Future<String> exportVaultJson() async {
    final all = await getAllGames();
    final saved = all
        .where((g) => g.status == ClaimStatus.claimed || g.isBookmarked)
        .map((g) => g.toMap()..remove('id'))
        .toList();
    final watch = (await getWatchlist()).map((w) => w.toMap()).toList();
    final prefs = {
      'theme_mode': await getSetting('theme_mode', 'system'),
      'glass_accent': await getSetting('glass_accent', 'ocean'),
      'epic_country': await getSetting('epic_country', 'IN'),
      'sync_hours': await getSetting('sync_hours', '6'),
      'extra_stores': await getSetting('extra_stores', '1'),
      'steam_profile': await getSetting('steam_profile', ''),
      'discord_webhook': await getSetting('discord_webhook', ''),
      'pc_ram_gb': await getSetting('pc_ram_gb', '16'),
      'pc_gpu_tier': await getSetting('pc_gpu_tier', 'mid'),
      'pc2_ram_gb': await getSetting('pc2_ram_gb', '8'),
      'pc2_gpu_tier': await getSetting('pc2_gpu_tier', 'integrated'),
      'display_currency': await getSetting('display_currency', 'INR'),
      'oled_black': await getSetting('oled_black', '0'),
      'glass_blur': await getSetting('glass_blur', '18'),
      'compact_cards': await getSetting('compact_cards', '0'),
      'hide_free_weekends': await getSetting('hide_free_weekends', '0'),
      'data_saver': await getSetting('data_saver', '0'),
      'net_speed_mbps': await getSetting('net_speed_mbps', '100'),
      'assisted_claim': await getSetting('assisted_claim', '0'),
      'quiet_start_hour': await getSetting('quiet_start_hour', '23'),
      'quiet_end_hour': await getSetting('quiet_end_hour', '8'),
      'support_link': await getSetting('support_link', ''),
    };
    return jsonEncode({
      'version': 9,
      'updated_at': DateTime.now().toIso8601String(),
      'preferences': prefs,
      'games': saved,
      'watchlist': watch,
    });
  }

  Future<int> importVaultJson(String rawJson) async {
    final decoded = jsonDecode(rawJson) as Map<String, dynamic>;
    final prefs = decoded['preferences'] as Map<String, dynamic>?;
    if (prefs != null) {
      for (final entry in prefs.entries) {
        if (entry.value is String && (entry.value as String).isNotEmpty) {
          await setSetting(entry.key, entry.value as String);
        }
      }
    }
    final list = (decoded['games'] as List<dynamic>?) ?? const [];
    var count = 0;
    for (final item in list) {
      final game = FreeGame.fromMap(Map<String, Object?>.from(item as Map));
      await _database.insert(
        'games',
        game.toMap()..remove('id'),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      count++;
    }
    final watchList = (decoded['watchlist'] as List<dynamic>?) ?? const [];
    for (final w in watchList) {
      final item = WatchlistItem.fromMap(Map<String, Object?>.from(w as Map));
      await upsertWatchlistItem(item);
    }
    return count;
  }

  Future<void> clearAllGames() async {
    await _database.delete('games');
  }
}
