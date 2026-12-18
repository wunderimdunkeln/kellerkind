import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'app_version.dart';

/// Changelog of one released version (the GitHub release text, which the
/// release workflow takes from CHANGELOG.md).
class ReleaseNotes {
  const ReleaseNotes(this.version, this.notes);
  final AppVersion version;

  /// Markdown: `### Gruppe` headings and `- ` bullets.
  final String notes;
}

/// A newer release found on GitHub.
class UpdateInfo {
  const UpdateInfo({
    required this.version,
    required this.downloadUrl,
    required this.assetName,
    this.changes = const [],
    this.size,
  });

  final AppVersion version;
  final Uri downloadUrl;
  final String assetName;

  /// What is new, newest version first: every release between the
  /// installed version (exclusive) and [version] (inclusive), so skipping
  /// an update does not hide its changes.
  final List<ReleaseNotes> changes;
  final int? size;
}

/// Checks GitHub Releases for a newer installer, downloads it and hands
/// over to it. The installer (Inno Setup, see `installer/kellerkind.iss`)
/// runs silently, replaces the files and starts the app again.
class UpdateService {
  UpdateService({
    this.repo = 'wunderimdunkeln/kellerkind',
    String currentVersion = kBuildVersion,
  }) : current = AppVersion.tryParse(currentVersion);

  final String repo;

  /// Version of the running app, or null in dev builds.
  final AppVersion? current;

  static final _assetPattern = RegExp(r'^kellerkind-setup-.*\.exe$');

  /// Only release builds on Windows update themselves.
  bool get enabled => current != null && Platform.isWindows;

  /// Returns the newest release if it is newer than [current], else null.
  Future<UpdateInfo?> check() async {
    final cur = current;
    if (cur == null) return null;
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    try {
      final req = await client.getUrl(
        Uri.https('api.github.com', '/repos/$repo/releases', {
          'per_page': '30',
        }),
      );
      req.headers
        ..set(HttpHeaders.acceptHeader, 'application/vnd.github+json')
        ..set(HttpHeaders.userAgentHeader, 'kellerkind-updater');
      final res = await req.close().timeout(const Duration(seconds: 15));
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode != 200) {
        throw HttpException('GitHub antwortet mit ${res.statusCode}');
      }
      return parseReleases(jsonDecode(body) as List<dynamic>, cur);
    } finally {
      client.close(force: true);
    }
  }

  /// Picks the newest release with an installer from the GitHub release
  /// list JSON and collects the notes of all releases newer than [current].
  /// Pure, for tests.
  static UpdateInfo? parseReleases(List<dynamic> releases, AppVersion current) {
    final newer = <(AppVersion, Map<String, dynamic>)>[];
    for (final r in releases.whereType<Map<String, dynamic>>()) {
      if (r['draft'] == true || r['prerelease'] == true) continue;
      final v = AppVersion.tryParse(r['tag_name'] as String?);
      if (v != null && v > current) newer.add((v, r));
    }
    newer.sort((a, b) => b.$1.compareTo(a.$1));
    for (final (i, (version, release)) in newer.indexed) {
      final asset = _installer(release);
      if (asset == null) continue;
      return UpdateInfo(
        version: version,
        downloadUrl: Uri.parse(asset['browser_download_url'] as String),
        assetName: asset['name'] as String,
        size: asset['size'] as int?,
        changes: [
          for (final (v, r) in newer.skip(i))
            if ((r['body'] as String? ?? '').trim().isNotEmpty)
              ReleaseNotes(v, (r['body'] as String).trim()),
        ],
      );
    }
    return null;
  }

  static Map<String, dynamic>? _installer(Map<String, dynamic> release) {
    final assets = (release['assets'] as List?) ?? const [];
    for (final a in assets.whereType<Map<String, dynamic>>()) {
      final name = a['name'] as String? ?? '';
      if (a['browser_download_url'] is String && _assetPattern.hasMatch(name)) {
        return a;
      }
    }
    return null;
  }

  /// Downloads the installer into the temp folder. [onProgress] gets 0..1,
  /// or null while the total size is unknown.
  Future<File> download(
    UpdateInfo info, {
    void Function(double? progress)? onProgress,
  }) async {
    final dir = await Directory.systemTemp.createTemp('kellerkind-update');
    final file = File('${dir.path}${Platform.pathSeparator}${info.assetName}');
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client.getUrl(info.downloadUrl);
      req.headers.set(HttpHeaders.userAgentHeader, 'kellerkind-updater');
      final res = await req.close();
      if (res.statusCode != 200) {
        throw HttpException('Download fehlgeschlagen (${res.statusCode})');
      }
      final total = res.contentLength > 0 ? res.contentLength : info.size;
      final sink = file.openWrite();
      var received = 0;
      try {
        await for (final chunk in res) {
          sink.add(chunk);
          received += chunk.length;
          onProgress?.call(total == null ? null : received / total);
        }
      } finally {
        await sink.close();
      }
      if (total != null && received != total) {
        throw const HttpException('Download unvollständig');
      }
      return file;
    } finally {
      client.close(force: true);
    }
  }

  /// Starts the installer silently and quits the app so its files can be
  /// replaced. The installer restarts Kellerkind when it is done.
  Future<Never> installAndExit(File installer) async {
    await Process.start(installer.path, const [
      '/SILENT',
      '/SP-',
      '/SUPPRESSMSGBOXES',
      '/NORESTART',
    ], mode: ProcessStartMode.detached);
    exit(0);
  }
}
