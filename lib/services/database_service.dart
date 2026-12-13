import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../models/free_game.dart';

class DatabaseService {
  DatabaseService._();
  static final DatabaseService instance = DatabaseService._();

  Database? _db;

  Future<void> init() async {
    if (_db != null) return;

    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    }

    final dir = await getApplicationSupportDirectory();
    await dir.create(recursive: true);
    final dbPath = p.join(dir.path, 'free_game_claimer.db');

    _db = await openDatabase(
      dbPath,
      version: 1,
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
            expires_at TEXT,
            status TEXT NOT NULL DEFAULT 'pending',
            discovered_at TEXT NOT NULL,
            claimed_at TEXT,
            UNIQUE(platform, external_id)
          )
        ''');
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

  /// Inserts newly discovered games while ignoring duplicates already in SQLite.
  /// Returns only the newly inserted games so callers can notify the user.
  Future<List<FreeGame>> upsertDiscoveredGames(List<FreeGame> discovered) async {
    final newlyAdded = <FreeGame>[];

    for (final game in discovered) {
      final existing = await _database.query(
        'games',
        columns: ['id'],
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
        if (id > 0) {
          newlyAdded.add(game.copyWith(id: id));
        }
      }
    }

    return newlyAdded;
  }

  Future<List<FreeGame>> getAllGames() async {
    final rows = await _database.query(
      'games',
      orderBy: "CASE status WHEN 'pending' THEN 0 WHEN 'captchaRequired' THEN 1 WHEN 'failed' THEN 2 ELSE 3 END, discovered_at DESC",
    );
    return rows.map(FreeGame.fromMap).toList();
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
        if (status == ClaimStatus.claimed)
          'claimed_at': DateTime.now().toIso8601String(),
      },
      where: 'platform = ? AND external_id = ?',
      whereArgs: [platform.name, externalId],
    );
  }
}
