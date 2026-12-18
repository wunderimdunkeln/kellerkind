import 'dart:convert';

import 'package:http/http.dart' as http;

import 'firebase_config.dart';

/// Tokens of a signed-in Firebase user.
class AuthSession {
  const AuthSession({
    required this.uid,
    required this.email,
    required this.idToken,
    required this.refreshToken,
    required this.expiresAt,
  });

  final String uid;
  final String? email;

  /// Sent as `Authorization: Bearer …` to Firestore. Valid for one hour.
  final String idToken;

  /// Long-lived; trades for a new [idToken]. Stored between app starts.
  final String refreshToken;
  final DateTime expiresAt;

  bool expiresWithin(Duration margin, DateTime now) =>
      !now.add(margin).isBefore(expiresAt);

  AuthSession copyWith({
    String? idToken,
    String? refreshToken,
    DateTime? expiresAt,
  }) => AuthSession(
    uid: uid,
    email: email,
    idToken: idToken ?? this.idToken,
    refreshToken: refreshToken ?? this.refreshToken,
    expiresAt: expiresAt ?? this.expiresAt,
  );

  Map<String, dynamic> toJson() => {
    'uid': uid,
    'email': email,
    'idToken': idToken,
    'refreshToken': refreshToken,
    'expiresAt': expiresAt.toIso8601String(),
  };

  factory AuthSession.fromJson(Map<String, dynamic> j) => AuthSession(
    uid: j['uid'] as String,
    email: j['email'] as String?,
    idToken: j['idToken'] as String,
    refreshToken: j['refreshToken'] as String,
    expiresAt: DateTime.parse(j['expiresAt'] as String),
  );
}

/// Login failed; [message] is German and ready to show.
class AuthException implements Exception {
  const AuthException(this.code, this.message);
  final String code;
  final String message;
  @override
  String toString() => 'AuthException($code): $message';
}

/// Firebase Authentication over its REST API (Identity Toolkit), in pure
/// Dart. The FlutterFire plugin supports Windows only for development, the
/// REST API works the same on Windows and iPad.
class FirebaseAuthClient {
  FirebaseAuthClient({
    this.config = FirebaseConfig.mybrevet,
    http.Client? httpClient,
    DateTime Function()? clock,
  }) : _http = httpClient ?? http.Client(),
       _now = clock ?? DateTime.now;

  final FirebaseConfig config;
  final http.Client _http;
  final DateTime Function() _now;

  Uri _toolkit(String method) => Uri.parse(
    'https://identitytoolkit.googleapis.com/v1/accounts:$method'
    '?key=${config.apiKey}',
  );

  Future<AuthSession> signIn(String email, String password) =>
      _passwordCall('signInWithPassword', email, password);

  Future<AuthSession> signUp(String email, String password) =>
      _passwordCall('signUp', email, password);

  /// Sends Firebase's reset mail. Also sets a first password for accounts
  /// that so far only sign in with Google in mybrevet.
  Future<void> sendPasswordReset(String email) async {
    await _post(_toolkit('sendOobCode'), {
      'requestType': 'PASSWORD_RESET',
      'email': email.trim(),
    });
  }

  /// Sets a new password. Firebase wants a recent login for that, so the
  /// caller signs in again first. Returns the new tokens (the old refresh
  /// token stops working).
  Future<AuthSession> changePassword(AuthSession s, String newPassword) async {
    final j = await _post(_toolkit('update'), {
      'idToken': s.idToken,
      'password': newPassword,
      'returnSecureToken': true,
    });
    return s.copyWith(
      idToken: j['idToken'] as String?,
      refreshToken: j['refreshToken'] as String?,
      expiresAt: j['expiresIn'] == null ? null : _expiry(j['expiresIn']),
    );
  }

  /// Trades the refresh token for a fresh ID token.
  Future<AuthSession> refresh(AuthSession s) async {
    final res = await _http.post(
      Uri.parse(
        'https://securetoken.googleapis.com/v1/token?key=${config.apiKey}',
      ),
      headers: {'Content-Type': 'application/x-www-form-urlencoded'},
      body: {'grant_type': 'refresh_token', 'refresh_token': s.refreshToken},
    );
    final j = _decode(res);
    return s.copyWith(
      idToken: j['id_token'] as String,
      refreshToken: j['refresh_token'] as String,
      expiresAt: _expiry(j['expires_in']),
    );
  }

  Future<AuthSession> _passwordCall(
    String method,
    String email,
    String password,
  ) async {
    final j = await _post(_toolkit(method), {
      'email': email.trim(),
      'password': password,
      'returnSecureToken': true,
    });
    return AuthSession(
      uid: j['localId'] as String,
      email: j['email'] as String? ?? email.trim(),
      idToken: j['idToken'] as String,
      refreshToken: j['refreshToken'] as String,
      expiresAt: _expiry(j['expiresIn']),
    );
  }

  DateTime _expiry(Object? expiresIn) =>
      _now().add(Duration(seconds: int.tryParse('$expiresIn') ?? 3600));

  Future<Map<String, dynamic>> _post(Uri uri, Map<String, Object?> body) async {
    final http.Response res;
    try {
      res = await _http.post(
        uri,
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(body),
      );
    } on Exception {
      throw const AuthException('NETWORK', 'Keine Verbindung zum Server.');
    }
    return _decode(res);
  }

  Map<String, dynamic> _decode(http.Response res) {
    Map<String, dynamic>? j;
    try {
      j = jsonDecode(res.body) as Map<String, dynamic>;
    } on Object {
      j = null;
    }
    if (res.statusCode == 200 && j != null) return j;
    final err = j?['error'];
    final raw = err is Map
        ? '${err['message'] ?? ''}'
        : '${j?['error_description'] ?? err ?? res.statusCode}';
    // Messages look like "WEAK_PASSWORD : Password should be at least…".
    final code = raw.split(' ').first.trim();
    throw AuthException(code, authMessage(code));
  }
}

/// German text for Firebase Auth error codes.
String authMessage(String code) => switch (code) {
  'INVALID_LOGIN_CREDENTIALS' ||
  'INVALID_PASSWORD' ||
  'EMAIL_NOT_FOUND' => 'E-Mail oder Passwort stimmt nicht.',
  'INVALID_EMAIL' => 'Die E-Mail-Adresse ist ungültig.',
  'MISSING_PASSWORD' => 'Bitte ein Passwort eingeben.',
  'EMAIL_EXISTS' => 'Zu dieser E-Mail gibt es schon ein Konto. Bitte anmelden.',
  'WEAK_PASSWORD' => 'Das Passwort braucht mindestens 6 Zeichen.',
  'USER_DISABLED' => 'Dieses Konto ist gesperrt.',
  'TOO_MANY_ATTEMPTS_TRY_LATER' =>
    'Zu viele Versuche. Bitte später noch einmal probieren.',
  'TOKEN_EXPIRED' ||
  'INVALID_REFRESH_TOKEN' ||
  'USER_NOT_FOUND' => 'Die Anmeldung ist abgelaufen. Bitte neu anmelden.',
  'CREDENTIAL_TOO_OLD_LOGIN_AGAIN' => 'Bitte zur Sicherheit erst neu anmelden.',
  'NETWORK' => 'Keine Verbindung zum Server.',
  _ => 'Anmeldung fehlgeschlagen ($code).',
};
