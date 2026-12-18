import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import 'fit_encoder.dart';
import 'ride_recording.dart';
import 'strava/secure_token_store.dart';
import 'strava/strava_client.dart';
import 'strava/strava_config.dart';
import 'strava/strava_token.dart';

/// Ready-to-use Strava export for the UI: connection state, connect /
/// disconnect, and "upload this ride".
///
/// One instance per user profile; each profile gets its own token file.
class StravaExporter extends ChangeNotifier {
  StravaExporter(this.client, {UrlOpener? openUrl})
    : _openUrl = openUrl ?? _launch;

  /// Uses the credentials from `--dart-define` and keeps the token in the
  /// OS-protected storage, separately per [profileId].
  static Future<StravaExporter> forProfile(String profileId) async {
    final dir = await getApplicationSupportDirectory();
    final safeId = profileId.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    final exporter = StravaExporter(
      StravaClient(
        config: StravaConfig.fromEnvironment,
        tokenStore: SecureTokenStore(
          key: 'strava_$safeId',
          // Plaintext file of versions up to 1.0.20, migrated and deleted.
          legacyFile: File(
            '${dir.path}${Platform.pathSeparator}strava_$safeId.json',
          ),
        ),
      ),
    );
    await exporter.refresh();
    return exporter;
  }

  static Future<bool> _launch(Uri url) =>
      launchUrl(url, mode: LaunchMode.externalApplication);

  final StravaClient client;
  final UrlOpener _openUrl;

  StravaToken? _token;
  bool _busy = false;

  /// Message of the last failed action, shown until the next one starts.
  String? lastError;

  bool get isAvailable => client.config.isConfigured;
  bool get isConnected => _token != null;
  String? get athleteName => _token?.athleteName;
  bool get busy => _busy;

  /// Reloads the stored connection (call once at start).
  Future<void> refresh() async {
    _token = await client.tokenStore.load();
    notifyListeners();
  }

  Future<void> connect() => _run(() async {
    _token = await client.connect(openUrl: _openUrl);
  });

  Future<void> disconnect() => _run(() async {
    await client.disconnect();
    _token = null;
  });

  /// Encodes [ride] as FIT and uploads it. Throws [StravaException].
  Future<StravaUploadResult> upload(
    RideRecording ride, {
    String? name,
    String? description,
  }) async {
    late StravaUploadResult result;
    await _run(() async {
      result = await client.uploadFit(
        FitEncoder.encode(ride),
        externalId: externalIdFor(ride),
        name: name ?? ride.name,
        description: description ?? ride.description,
      );
    });
    return result;
  }

  /// Stable per ride, so uploading the same ride twice is a duplicate.
  static String externalIdFor(RideRecording ride) =>
      'kellerkind-${ride.start.toUtc().millisecondsSinceEpoch ~/ 1000}';

  /// Writes the FIT file to [directory] (e.g. the user's Documents) and
  /// returns it. Works without Strava.
  static Future<File> saveFit(RideRecording ride, Directory directory) async {
    final t = ride.start.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    final file = File(
      '${directory.path}${Platform.pathSeparator}'
      'kellerkind_${t.year}-${two(t.month)}-${two(t.day)}_'
      '${two(t.hour)}${two(t.minute)}.fit',
    );
    await file.writeAsBytes(FitEncoder.encode(ride), flush: true);
    return file;
  }

  Future<void> _run(Future<void> Function() action) async {
    _busy = true;
    lastError = null;
    notifyListeners();
    try {
      await action();
    } on Object catch (e) {
      _token = await client.tokenStore.load();
      final error = e is StravaException
          ? e
          : StravaException('Unerwarteter Fehler: $e');
      lastError = error.message;
      // Anything else (file system, parsing) used to escape the UI's
      // StravaException handlers and fail silently.
      throw error;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    client.close();
    super.dispose();
  }
}
