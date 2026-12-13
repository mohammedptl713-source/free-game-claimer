import 'dart:convert';

import 'package:http/http.dart' as http;

import 'database_service.dart';

class CloudSyncResult {
  final bool ok;
  final String message;
  final int restoredCount;

  const CloudSyncResult({
    required this.ok,
    required this.message,
    this.restoredCount = 0,
  });
}

/// Private GitHub Gist Cloud Sync:
/// Sign in with a GitHub Personal Access Token (gist scope).
/// Your claimed games, bookmarks & preferences are saved privately under your GitHub account,
/// so reinstalling the app or switching phones restores everything with one tap.
class CloudSyncService {
  CloudSyncService._();
  static final CloudSyncService instance = CloudSyncService._();

  static const _gistFilename = 'lootdrop_cloud_vault.json';
  static const _gistDescription = 'LootDrop Private Cloud Vault Backup';

  Future<String> get signedInUser async =>
      DatabaseService.instance.getSetting('cloud_github_user', '');

  Future<String> get lastSyncTime async =>
      DatabaseService.instance.getSetting('cloud_last_sync', '');

  Future<bool> get isLoggedIn async {
    final token =
        await DatabaseService.instance.getSetting('cloud_github_token', '');
    return token.trim().isNotEmpty;
  }

  Future<CloudSyncResult> signInWithToken(String rawToken) async {
    final token = rawToken.trim();
    if (token.isEmpty) {
      return const CloudSyncResult(ok: false, message: 'Token cannot be empty.');
    }

    try {
      final resp = await http.get(
        Uri.parse('https://api.github.com/user'),
        headers: _headers(token),
      );
      if (resp.statusCode != 200) {
        return const CloudSyncResult(
          ok: false,
          message: 'Invalid token. Make sure it has the "gist" permission.',
        );
      }
      final data = jsonDecode(resp.body) as Map<String, dynamic>;
      final login = (data['login'] as String?) ?? 'GitHub User';
      await DatabaseService.instance.setSetting('cloud_github_token', token);
      await DatabaseService.instance.setSetting('cloud_github_user', login);

      // Immediately check if an existing cloud vault exists and restore it!
      final restore = await restoreFromCloud();
      if (restore.ok && restore.restoredCount > 0) {
        return CloudSyncResult(
          ok: true,
          message: 'Signed in as @$login & restored ${restore.restoredCount} saved game(s)!',
          restoredCount: restore.restoredCount,
        );
      }

      // Otherwise push current local data as the initial cloud backup
      await backupToCloud();
      return CloudSyncResult(
        ok: true,
        message: 'Signed in as @$login — Cloud Backup active!',
      );
    } catch (e) {
      return CloudSyncResult(ok: false, message: 'Login failed: $e');
    }
  }

  Future<void> signOut() async {
    await DatabaseService.instance.setSetting('cloud_github_token', '');
    await DatabaseService.instance.setSetting('cloud_github_user', '');
    await DatabaseService.instance.setSetting('cloud_gist_id', '');
    await DatabaseService.instance.setSetting('cloud_last_sync', '');
  }

  Future<CloudSyncResult> backupToCloud() async {
    final token =
        (await DatabaseService.instance.getSetting('cloud_github_token', '')).trim();
    if (token.isEmpty) {
      return const CloudSyncResult(ok: false, message: 'Sign in to Cloud Account first.');
    }

    try {
      final payload = await DatabaseService.instance.exportVaultJson();
      var gistId = await _findOrGetGistId(token);

      final body = jsonEncode({
        'description': _gistDescription,
        'public': false,
        'files': {
          _gistFilename: {'content': payload},
        },
      });

      final http.Response resp;
      if (gistId != null && gistId.isNotEmpty) {
        resp = await http.patch(
          Uri.parse('https://api.github.com/gists/$gistId'),
          headers: _headers(token),
          body: body,
        );
      } else {
        resp = await http.post(
          Uri.parse('https://api.github.com/gists'),
          headers: _headers(token),
          body: body,
        );
      }

      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        final data = jsonDecode(resp.body) as Map<String, dynamic>;
        final savedId = (data['id'] as String?) ?? gistId ?? '';
        if (savedId.isNotEmpty) {
          await DatabaseService.instance.setSetting('cloud_gist_id', savedId);
        }
        await DatabaseService.instance
            .setSetting('cloud_last_sync', DateTime.now().toIso8601String());
        return const CloudSyncResult(
          ok: true,
          message: 'Cloud backup synced securely!',
        );
      }
      return CloudSyncResult(
        ok: false,
        message: 'Cloud backup failed (HTTP ${resp.statusCode}).',
      );
    } catch (e) {
      return CloudSyncResult(ok: false, message: 'Sync error: $e');
    }
  }

  Future<CloudSyncResult> restoreFromCloud() async {
    final token =
        (await DatabaseService.instance.getSetting('cloud_github_token', '')).trim();
    if (token.isEmpty) {
      return const CloudSyncResult(ok: false, message: 'Sign in to Cloud Account first.');
    }

    try {
      final gistId = await _findOrGetGistId(token);
      if (gistId == null || gistId.isEmpty) {
        return const CloudSyncResult(
          ok: false,
          message: 'No cloud backup found yet for this account.',
        );
      }

      final resp = await http.get(
        Uri.parse('https://api.github.com/gists/$gistId'),
        headers: _headers(token),
      );
      if (resp.statusCode != 200) {
        return const CloudSyncResult(
          ok: false,
          message: 'Could not read cloud backup.',
        );
      }

      final data = jsonDecode(resp.body) as Map<String, dynamic>;
      final content =
          data['files']?[_gistFilename]?['content'] as String?;
      if (content == null || content.isEmpty) {
        return const CloudSyncResult(ok: false, message: 'Cloud backup file was empty.');
      }

      final count = await DatabaseService.instance.importVaultJson(content);
      await DatabaseService.instance
          .setSetting('cloud_last_sync', DateTime.now().toIso8601String());
      return CloudSyncResult(
        ok: true,
        message: 'Restored $count game(s) from your Cloud Vault!',
        restoredCount: count,
      );
    } catch (e) {
      return CloudSyncResult(ok: false, message: 'Restore error: $e');
    }
  }

  Future<String?> _findOrGetGistId(String token) async {
    final cached =
        (await DatabaseService.instance.getSetting('cloud_gist_id', '')).trim();
    if (cached.isNotEmpty) return cached;

    final resp = await http.get(
      Uri.parse('https://api.github.com/gists?per_page=30'),
      headers: _headers(token),
    );
    if (resp.statusCode != 200) return null;

    final list = jsonDecode(resp.body) as List<dynamic>;
    for (final raw in list) {
      final gist = raw as Map<String, dynamic>;
      final files = gist['files'] as Map<String, dynamic>?;
      if (files != null && files.containsKey(_gistFilename)) {
        final id = gist['id'] as String?;
        if (id != null && id.isNotEmpty) {
          await DatabaseService.instance.setSetting('cloud_gist_id', id);
          return id;
        }
      }
    }
    return null;
  }

  Map<String, String> _headers(String token) => {
        'Authorization': 'Bearer $token',
        'Accept': 'application/vnd.github+json',
        'User-Agent': 'LootDrop-Android/5.0',
      };
}
