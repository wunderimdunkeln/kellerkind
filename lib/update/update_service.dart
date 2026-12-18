import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'app_version.dart';

/// A newer release found on GitHub.
class UpdateInfo {
  const UpdateInfo({
    required this.version,
    required this.downloadUrl,
    required this.assetName,
    this.notes = '',
    this.size,
  });

  final AppVersion version;
  final Uri downloadUrl;
  final String assetName;
  final String notes;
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

  /// Returns the latest release if it is newer than [current], else null.
  Future<UpdateInfo?> check() async {
    final cur = current;
    if (cur == null) return null;
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    try {
      final req = await client.getUrl(
        Uri.https('api.github.com', '/repos/$repo/releases/latest'),
      );
      req.headers
        ..set(HttpHeaders.acceptHeader, 'application/vnd.github+json')
        ..set(HttpHeaders.userAgentHeader, 'kellerkind-updater');
      final res = await req.close().timeout(const Duration(seconds: 15));
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode == 404) return null; // no release yet
      if (res.statusCode != 200) {
        throw HttpException('GitHub antwortet mit ${res.statusCode}');
      }
      return parseRelease(jsonDecode(body) as Map<String, dynamic>, cur);
    } finally {
      client.close(force: true);
    }
  }

  /// Picks the installer asset from a GitHub release JSON. Pure, for tests.
  static UpdateInfo? parseRelease(
    Map<String, dynamic> release,
    AppVersion current,
  ) {
    if (release['draft'] == true || release['prerelease'] == true) {
      return null;
    }
    final version = AppVersion.tryParse(release['tag_name'] as String?);
    if (version == null || !(version > current)) return null;
    final assets = (release['assets'] as List?) ?? const [];
    for (final a in assets.whereType<Map<String, dynamic>>()) {
      final name = a['name'] as String? ?? '';
      final url = a['browser_download_url'] as String?;
      if (url != null && _assetPattern.hasMatch(name)) {
        return UpdateInfo(
          version: version,
          downloadUrl: Uri.parse(url),
          assetName: name,
          notes: release['body'] as String? ?? '',
          size: a['size'] as int?,
        );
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
