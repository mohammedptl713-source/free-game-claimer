import 'dart:convert';

import 'package:http/http.dart' as http;

class AppUpdateInfo {
  final String latestVersion;
  final String releaseNotes;
  final String downloadUrl;
  final String releasePageUrl;

  const AppUpdateInfo({
    required this.latestVersion,
    required this.releaseNotes,
    required this.downloadUrl,
    required this.releasePageUrl,
  });
}

class UpdateService {
  UpdateService._();
  static final UpdateService instance = UpdateService._();

  static const String currentVersion = '8.1.3';
  static const String repoSlug = 'mohammedptl713-source/free-game-claimer';

  /// Set via --dart-define=PLAY_STORE_BUILD=true for Google Play Console builds.
  static const bool isPlayStoreBuild =
      bool.fromEnvironment('PLAY_STORE_BUILD', defaultValue: false);

  Future<AppUpdateInfo?> checkForUpdate() async {
    if (isPlayStoreBuild) return null;
    try {
      final resp = await http.get(
        Uri.parse('https://api.github.com/repos/$repoSlug/releases/latest'),
        headers: const {
          'Accept': 'application/vnd.github+json',
          'User-Agent': 'LootDrop-Android/$currentVersion',
        },
      );
      if (resp.statusCode != 200) return null;

      final data = jsonDecode(resp.body) as Map<String, dynamic>;
      final rawTag = ((data['tag_name'] as String?) ?? '').trim();
      final latest = rawTag.replaceFirst(RegExp(r'^v', caseSensitive: false), '');
      if (latest.isEmpty || !_isNewer(latest, currentVersion)) return null;

      final htmlUrl = (data['html_url'] as String?) ??
          'https://github.com/$repoSlug/releases/latest';
      final notes =
          ((data['body'] as String?) ?? 'Bug fixes and improvements.').trim();

      String downloadUrl = htmlUrl;
      final assets = (data['assets'] as List<dynamic>?) ?? const [];
      for (final raw in assets) {
        final asset = raw as Map<String, dynamic>;
        final name = ((asset['name'] as String?) ?? '').toLowerCase();
        final url = asset['browser_download_url'] as String?;
        if (name.endsWith('.apk') && url != null && url.isNotEmpty) {
          downloadUrl = url;
          break;
        }
      }

      return AppUpdateInfo(
        latestVersion: latest,
        releaseNotes: notes,
        downloadUrl: downloadUrl,
        releasePageUrl: htmlUrl,
      );
    } catch (_) {
      return null;
    }
  }

  bool _isNewer(String candidate, String current) {
    final a = candidate.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    final b = current.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    final len = a.length > b.length ? a.length : b.length;
    for (var i = 0; i < len; i++) {
      final av = i < a.length ? a[i] : 0;
      final bv = i < b.length ? b[i] : 0;
      if (av > bv) return true;
      if (av < bv) return false;
    }
    return false;
  }
}
