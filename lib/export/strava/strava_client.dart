import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:http/http.dart' as http;

import 'strava_config.dart';
import 'strava_token.dart';

/// Something went wrong talking to Strava. [message] is meant for the user.
class StravaException implements Exception {
  const StravaException(this.message, {this.statusCode});
  final String message;
  final int? statusCode;

  @override
  String toString() => 'StravaException($statusCode): $message';
}

/// The upload was rejected because Strava already has this ride.
class StravaDuplicateException extends StravaException {
  const StravaDuplicateException(super.message, {this.activityId});
  final int? activityId;
}

/// Result of a finished upload.
class StravaUploadResult {
  const StravaUploadResult(this.activityId);
  final int activityId;
  Uri get activityUrl =>
      Uri.parse('https://www.strava.com/activities/$activityId');
}

/// Opens [url] in the user's browser. Injected so tests need no browser.
typedef UrlOpener = Future<bool> Function(Uri url);

/// Talks to the Strava API: OAuth (desktop loopback flow), token refresh
/// and FIT uploads.
class StravaClient {
  StravaClient({
    required this.config,
    required this.tokenStore,
    http.Client? httpClient,
    DateTime Function()? clock,
    this.pollInterval = const Duration(seconds: 2),
    this.pollTimeout = const Duration(minutes: 2),
  }) : _http = httpClient ?? http.Client(),
       _clock = clock ?? DateTime.now;

  static final _base = Uri.parse('https://www.strava.com');

  final StravaConfig config;
  final StravaTokenStore tokenStore;
  final http.Client _http;
  final DateTime Function() _clock;
  final Duration pollInterval;
  final Duration pollTimeout;

  // ---------------------------------------------------------------- OAuth

  /// Builds the URL the user approves access on.
  Uri authorizeUrl({required Uri redirectUri, required String state}) =>
      _base.replace(
        path: '/oauth/authorize',
        queryParameters: {
          'client_id': config.clientId,
          'redirect_uri': redirectUri.toString(),
          'response_type': 'code',
          'approval_prompt': 'auto',
          'scope': StravaConfig.requestedScopes,
          'state': state,
        },
      );

  /// Runs the full sign-in: starts a one-shot web server on 127.0.0.1,
  /// opens the Strava consent page in the browser via [openUrl], waits for
  /// the redirect, exchanges the code and stores the token.
  Future<StravaToken> connect({
    required UrlOpener openUrl,
    Duration timeout = const Duration(minutes: 5),
  }) async {
    if (!config.isConfigured) {
      throw const StravaException(
        'Strava ist in diesem Build nicht eingerichtet (Client-ID fehlt).',
      );
    }
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    try {
      final redirect = Uri.parse(
        'http://127.0.0.1:${server.port}/strava-callback',
      );
      final state = _randomState();
      // The browser only gets its answer once the code is exchanged and
      // the token stored, so "Verbunden" there really means connected.
      final result = _awaitCallback(server, state)
        // Errors are surfaced by the await below; this only stops them from
        // being reported as unhandled if we bail out before that.
        ..ignore();
      if (!await openUrl(authorizeUrl(redirectUri: redirect, state: state))) {
        throw const StravaException('Browser konnte nicht geöffnet werden.');
      }
      return await result.timeout(
        timeout,
        onTimeout: () => throw const StravaException(
          'Keine Antwort von Strava. Bitte erneut verbinden.',
        ),
      );
    } finally {
      await server.close(force: true);
    }
  }

  Future<StravaToken> _awaitCallback(HttpServer server, String state) async {
    await for (final req in server) {
      if (req.uri.path != '/strava-callback') {
        req.response.statusCode = HttpStatus.notFound;
        await req.response.close();
        continue;
      }
      final q = req.uri.queryParameters;
      StravaToken? token;
      Object? failure;
      if (q['state'] != state) {
        failure = const StravaException(
          'Ungültige Antwort (state stimmt nicht).',
        );
      } else if (q['error'] != null) {
        failure = const StravaException('Zugriff wurde nicht erlaubt.');
      } else if (!(q['scope'] ?? '').split(',').contains(StravaConfig.scope)) {
        failure = const StravaException(
          'Bitte beim Verbinden das Hochladen von Aktivitäten erlauben.',
        );
      } else if (q['code'] == null) {
        failure = const StravaException('Strava hat keinen Code geschickt.');
      } else {
        try {
          token = await exchangeCode(q['code']!);
        } on Object catch (e) {
          failure = e is StravaException
              ? e
              : StravaException('Verbindung fehlgeschlagen: $e');
        }
      }
      final message = failure is StravaException ? failure.message : null;
      req.response
        ..statusCode = token != null ? HttpStatus.ok : HttpStatus.badRequest
        ..headers.contentType = ContentType.html
        ..write(_callbackPage(message));
      await req.response.close();
      if (token != null) return token;
      throw failure!;
    }
    throw const StravaException('Anmeldung abgebrochen.');
  }

  static String _callbackPage(String? error) {
    final text = error == null
        ? 'Kellerkind ist jetzt mit Strava verbunden. Du kannst dieses '
              'Fenster schließen.'
        : const HtmlEscape().convert(error);
    return '<!DOCTYPE html><html lang="de"><meta charset="utf-8">'
        '<title>Kellerkind</title><body style="font-family:sans-serif;'
        'padding:48px"><h1>${error == null ? 'Verbunden' : 'Fehler'}</h1>'
        '<p>$text</p></body></html>';
  }

  static String _randomState() {
    final r = Random.secure();
    return base64UrlEncode(List.generate(16, (_) => r.nextInt(256)));
  }

  /// Exchanges an authorization code for tokens and stores them.
  Future<StravaToken> exchangeCode(String code) async {
    final json = await _tokenRequest({
      'grant_type': 'authorization_code',
      'code': code,
    }, initial: true);
    final token = StravaToken.fromTokenResponse(json);
    await tokenStore.save(token);
    return token;
  }

  /// Returns a token valid for at least 5 more minutes, refreshing it if
  /// needed. Null when not connected.
  Future<StravaToken?> validToken() async {
    final token = await tokenStore.load();
    if (token == null) return null;
    if (!token.expiresWithin(const Duration(minutes: 5), _clock())) {
      return token;
    }
    final json = await _tokenRequest({
      'grant_type': 'refresh_token',
      'refresh_token': token.refreshToken,
    });
    final fresh = StravaToken.fromTokenResponse(json, previous: token);
    await tokenStore.save(fresh);
    return fresh;
  }

  Future<Map<String, dynamic>> _tokenRequest(
    Map<String, String> body, {
    bool initial = false,
  }) async {
    final res = await _http.post(
      _base.replace(path: '/oauth/token'),
      body: {
        'client_id': config.clientId,
        'client_secret': config.clientSecret,
        ...body,
      },
    );
    if (initial && res.statusCode >= 400 && res.statusCode < 500) {
      // Usually a wrong client secret or client ID in the build.
      throw StravaException(
        'Strava hat die Anmeldung abgelehnt (${_reason(res)}). '
        'Client-ID und Client-Secret der Strava-App prüfen.',
        statusCode: res.statusCode,
      );
    }
    if (res.statusCode == 400 || res.statusCode == 401) {
      // Refresh token revoked (user removed the app on strava.com).
      await tokenStore.clear();
      throw StravaException(
        'Strava-Verbindung ist abgelaufen. Bitte neu verbinden.',
        statusCode: res.statusCode,
      );
    }
    _check(res);
    return jsonDecode(res.body) as Map<String, dynamic>;
  }

  /// Revokes access on Strava and forgets the token.
  Future<void> disconnect() async {
    final token = await tokenStore.load();
    await tokenStore.clear();
    if (token == null) return;
    try {
      await _http.post(
        _base.replace(path: '/oauth/deauthorize'),
        body: {'access_token': token.accessToken},
      );
    } on Object {
      // Best effort: locally we are disconnected either way.
    }
  }

  // ------------------------------------------------------------- Activities

  /// Activity summaries started after [after], oldest first, as Strava
  /// returns them (`GET /athlete/activities`). Fetches up to [maxPages]
  /// pages of 200.
  Future<List<Map<String, dynamic>>> listActivities({
    required DateTime after,
    int maxPages = 10,
  }) async {
    final token = await validToken();
    if (token == null) {
      throw const StravaException('Nicht mit Strava verbunden.');
    }
    final all = <Map<String, dynamic>>[];
    for (var page = 1; page <= maxPages; page++) {
      final res = await _http.get(
        _base.replace(
          path: '/api/v3/athlete/activities',
          queryParameters: {
            'after': '${after.toUtc().millisecondsSinceEpoch ~/ 1000}',
            'per_page': '200',
            'page': '$page',
          },
        ),
        headers: {'Authorization': 'Bearer ${token.accessToken}'},
      );
      if (res.statusCode == 401) {
        throw StravaException(
          'Kellerkind darf deine Strava-Aktivitäten noch nicht lesen. '
          'Bitte Strava trennen und neu verbinden, dabei das Lesen erlauben.',
          statusCode: res.statusCode,
        );
      }
      _check(res);
      final list = (jsonDecode(res.body) as List).cast<Map<String, dynamic>>();
      all.addAll(list);
      if (list.length < 200) break;
    }
    return all;
  }

  /// One page of activity summaries, newest first.
  Future<List<Map<String, dynamic>>> latestActivities({
    int page = 1,
    int perPage = 50,
  }) async => _maps(
    await _read(
      '/api/v3/athlete/activities',
      query: {'page': '$page', 'per_page': '$perPage'},
      denied: _noActivityAccess,
    ),
  );

  // ----------------------------------------------------- Routes and streams

  static const _noActivityAccess =
      'Kellerkind darf deine Strava-Aktivitäten noch nicht lesen. '
      'Bitte Strava trennen und neu verbinden, dabei das Lesen erlauben.';
  static const _noRouteAccess =
      'Kellerkind darf deine Strava-Routen noch nicht lesen. '
      'Bitte Strava trennen und neu verbinden, dabei das Lesen erlauben.';

  /// One page of the routes the rider saved on Strava. Private ones only
  /// come with [StravaConfig.routeScope].
  Future<List<Map<String, dynamic>>> savedRoutes({
    int page = 1,
    int perPage = 50,
  }) async {
    var athlete = (await validToken())?.athleteId;
    if (athlete == null) {
      final me = await _read('/api/v3/athlete', denied: _noRouteAccess);
      athlete = ((me as Map)['id'] as num).toInt();
    }
    return _maps(
      await _read(
        '/api/v3/athletes/$athlete/routes',
        query: {'page': '$page', 'per_page': '$perPage'},
        denied: _noRouteAccess,
      ),
    );
  }

  /// Distance, elevation and track of an activity, by stream type.
  /// Types the activity does not have are missing.
  Future<Map<String, List<dynamic>>> activityStreams(String id) async =>
      _streams(
        await _read(
          '/api/v3/activities/$id/streams',
          query: {'keys': 'distance,altitude,latlng', 'key_by_type': 'true'},
          denied: _noActivityAccess,
        ),
      );

  /// The same for a saved route.
  Future<Map<String, List<dynamic>>> routeStreams(String id) async => _streams(
    await _read('/api/v3/routes/$id/streams', denied: _noRouteAccess),
  );

  static List<Map<String, dynamic>> _maps(Object? json) =>
      (json as List).cast<Map<String, dynamic>>();

  /// Strava answers either with an object keyed by type or, for routes,
  /// with a list of streams that each name their type.
  static Map<String, List<dynamic>> _streams(Object? json) => {
    if (json is Map)
      for (final MapEntry(:key, :value) in json.entries)
        if (value is Map && value['data'] is List)
          '$key': value['data'] as List,
    if (json is List)
      for (final s in json)
        if (s is Map && s['data'] is List) '${s['type']}': s['data'] as List,
  };

  /// GET [path] as the connected athlete. [denied] is the message when the
  /// connection lacks the permission.
  Future<Object?> _read(
    String path, {
    Map<String, String>? query,
    required String denied,
  }) async {
    final token = await validToken();
    if (token == null) {
      throw const StravaException('Nicht mit Strava verbunden.');
    }
    final res = await _http.get(
      _base.replace(path: path, queryParameters: query),
      headers: {'Authorization': 'Bearer ${token.accessToken}'},
    );
    if (res.statusCode == 401 || res.statusCode == 403) {
      throw StravaException(denied, statusCode: res.statusCode);
    }
    if (res.statusCode == 404) {
      throw StravaException(
        'Strava hat dazu keine Streckendaten.',
        statusCode: res.statusCode,
      );
    }
    _check(res);
    return jsonDecode(res.body);
  }

  // --------------------------------------------------------------- Upload

  /// Uploads a FIT file and waits until Strava has created the activity.
  ///
  /// [externalId] should be unique per ride (e.g. the start timestamp) so a
  /// retried upload is recognised as a duplicate.
  Future<StravaUploadResult> uploadFit(
    List<int> fitBytes, {
    required String externalId,
    String? name,
    String? description,
  }) async {
    final token = await validToken();
    if (token == null) {
      throw const StravaException('Nicht mit Strava verbunden.');
    }
    final req =
        http.MultipartRequest('POST', _base.replace(path: '/api/v3/uploads'))
          ..headers['Authorization'] = 'Bearer ${token.accessToken}'
          ..fields['data_type'] = 'fit'
          ..fields['trainer'] = '1'
          ..fields['external_id'] = externalId
          ..files.add(
            http.MultipartFile.fromBytes(
              'file',
              fitBytes,
              filename: '$externalId.fit',
            ),
          );
    if (name != null && name.isNotEmpty) req.fields['name'] = name;
    if (description != null && description.isNotEmpty) {
      req.fields['description'] = description;
    }
    final res = await http.Response.fromStream(await _http.send(req));
    _check(res);
    var status = jsonDecode(res.body) as Map<String, dynamic>;

    final deadline = _clock().add(pollTimeout);
    while (true) {
      final result = _uploadOutcome(status);
      if (result != null) {
        await _applyTitle(token, result.activityId, name, description);
        return result;
      }
      if (_clock().isAfter(deadline)) {
        throw const StravaException(
          'Strava verarbeitet die Fahrt noch. Sie erscheint gleich in '
          'deinem Profil.',
        );
      }
      await Future<void>.delayed(pollInterval);
      final poll = await _http.get(
        _base.replace(
          path: '/api/v3/uploads/${status['id_str'] ?? status['id']}',
        ),
        headers: {'Authorization': 'Bearer ${token.accessToken}'},
      );
      _check(poll);
      status = jsonDecode(poll.body) as Map<String, dynamic>;
    }
  }

  /// Strava does not reliably take the title from the upload form and
  /// may name the ride "Abendfahrt" or similar instead, so it is set again
  /// on the finished activity. Best effort: the upload itself succeeded.
  Future<void> _applyTitle(
    StravaToken token,
    int activityId,
    String? name,
    String? description,
  ) async {
    final fields = {
      if (name != null && name.isNotEmpty) 'name': name,
      if (description != null && description.isNotEmpty)
        'description': description,
    };
    if (fields.isEmpty) return;
    try {
      await _http.put(
        _base.replace(path: '/api/v3/activities/$activityId'),
        headers: {'Authorization': 'Bearer ${token.accessToken}'},
        body: fields,
      );
    } on Object {
      // Keep the upload result even if renaming fails.
    }
  }

  static final _duplicate = RegExp(r'duplicate of .*?(\d+)');

  StravaUploadResult? _uploadOutcome(Map<String, dynamic> status) {
    final activityId = (status['activity_id'] as num?)?.toInt();
    if (activityId != null) return StravaUploadResult(activityId);
    final error = status['error'] as String?;
    if (error != null && error.isNotEmpty) {
      if (error.contains('duplicate')) {
        final m = _duplicate.firstMatch(error);
        throw StravaDuplicateException(
          'Diese Fahrt ist schon auf Strava.',
          activityId: m == null ? null : int.tryParse(m.group(1)!),
        );
      }
      throw StravaException('Strava hat die Datei abgelehnt: $error');
    }
    return null; // still processing
  }

  /// Strava's own error text, e.g. "Authorization Error: client_secret
  /// invalid". Never contains the secret itself.
  static String _reason(http.Response res) {
    try {
      final j = jsonDecode(res.body) as Map<String, dynamic>;
      final parts = <String>[
        if (j['message'] is String) j['message'] as String,
        if (j['errors'] is List)
          for (final e in j['errors'] as List)
            if (e is Map) [e['field'], e['code']].whereType<String>().join(' '),
      ];
      if (parts.isNotEmpty) return parts.join(': ');
    } on Object {
      // not JSON
    }
    return 'HTTP ${res.statusCode}';
  }

  void _check(http.Response res) {
    if (res.statusCode >= 200 && res.statusCode < 300) return;
    final msg = switch (res.statusCode) {
      401 => 'Strava hat den Zugriff verweigert. Bitte neu verbinden.',
      429 => 'Strava-Limit erreicht. Bitte in ein paar Minuten erneut.',
      >= 500 => 'Strava ist gerade nicht erreichbar.',
      _ => 'Strava-Fehler ${res.statusCode}.',
    };
    throw StravaException(msg, statusCode: res.statusCode);
  }

  void close() => _http.close();
}
