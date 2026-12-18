import 'dart:convert';
import 'dart:io';

/// OAuth tokens for one Strava athlete.
class StravaToken {
  const StravaToken({
    required this.accessToken,
    required this.refreshToken,
    required this.expiresAt,
    this.athleteId,
    this.athleteName,
  });

  final String accessToken;
  final String refreshToken;

  /// When [accessToken] stops working (Strava: 6 hours after issue).
  final DateTime expiresAt;
  final int? athleteId;
  final String? athleteName;

  bool expiresWithin(Duration margin, DateTime now) =>
      !now.add(margin).isBefore(expiresAt);

  /// Reads a token response from `POST /oauth/token`. A refresh response
  /// has no athlete, so [previous] supplies it.
  factory StravaToken.fromTokenResponse(
    Map<String, dynamic> json, {
    StravaToken? previous,
  }) {
    final athlete = json['athlete'];
    String? name;
    int? id;
    if (athlete is Map<String, dynamic>) {
      id = (athlete['id'] as num?)?.toInt();
      name = [
        athlete['firstname'],
        athlete['lastname'],
      ].whereType<String>().where((s) => s.isNotEmpty).join(' ');
      if (name.isEmpty) name = null;
    }
    return StravaToken(
      accessToken: json['access_token'] as String,
      refreshToken: json['refresh_token'] as String,
      expiresAt: DateTime.fromMillisecondsSinceEpoch(
        (json['expires_at'] as num).toInt() * 1000,
        isUtc: true,
      ),
      athleteId: id ?? previous?.athleteId,
      athleteName: name ?? previous?.athleteName,
    );
  }

  Map<String, dynamic> toJson() => {
    'access_token': accessToken,
    'refresh_token': refreshToken,
    'expires_at': expiresAt.millisecondsSinceEpoch ~/ 1000,
    'athlete_id': athleteId,
    'athlete_name': athleteName,
  };

  factory StravaToken.fromJson(Map<String, dynamic> json) => StravaToken(
    accessToken: json['access_token'] as String,
    refreshToken: json['refresh_token'] as String,
    expiresAt: DateTime.fromMillisecondsSinceEpoch(
      (json['expires_at'] as num).toInt() * 1000,
      isUtc: true,
    ),
    athleteId: (json['athlete_id'] as num?)?.toInt(),
    athleteName: json['athlete_name'] as String?,
  );
}

/// Where the Strava token is kept between app starts.
abstract class StravaTokenStore {
  Future<StravaToken?> load();
  Future<void> save(StravaToken token);
  Future<void> clear();
}

/// Keeps the token in memory only (tests, or "don't remember me").
class MemoryTokenStore implements StravaTokenStore {
  MemoryTokenStore([this._token]);
  StravaToken? _token;

  @override
  Future<StravaToken?> load() async => _token;
  @override
  Future<void> save(StravaToken token) async => _token = token;
  @override
  Future<void> clear() async => _token = null;
}

/// Keeps the token as JSON in a file, e.g. one per user profile in the
/// app-support folder (on Windows under %APPDATA%, readable only by the
/// Windows user).
class FileTokenStore implements StravaTokenStore {
  FileTokenStore(this.file);
  final File file;

  @override
  Future<StravaToken?> load() async {
    if (!await file.exists()) return null;
    try {
      return StravaToken.fromJson(
        jsonDecode(await file.readAsString()) as Map<String, dynamic>,
      );
    } on Object {
      return null; // corrupt file: treat as not connected
    }
  }

  @override
  Future<void> save(StravaToken token) async {
    await file.parent.create(recursive: true);
    await file.writeAsString(jsonEncode(token.toJson()), flush: true);
  }

  @override
  Future<void> clear() async {
    if (await file.exists()) await file.delete();
  }
}
