import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import '../coach/history.dart';
import 'firebase_auth_client.dart';
import 'firestore_rest.dart';
import 'rider_profile.dart';

enum SyncState { signedOut, syncing, synced, error }

/// Where the login is kept between app starts.
abstract class SessionStore {
  Future<AuthSession?> load();
  Future<void> save(AuthSession s);
  Future<void> clear();
}

class MemorySessionStore implements SessionStore {
  AuthSession? _s;
  @override
  Future<AuthSession?> load() async => _s;
  @override
  Future<void> save(AuthSession s) async => _s = s;
  @override
  Future<void> clear() async => _s = null;
}

/// JSON file in the app-support folder (Windows: %APPDATA%, readable only by
/// the Windows user). Holds the refresh token, never the password.
class FileSessionStore implements SessionStore {
  FileSessionStore(this.file);
  final File file;

  @override
  Future<AuthSession?> load() async {
    if (!await file.exists()) return null;
    try {
      return AuthSession.fromJson(
        jsonDecode(await file.readAsString()) as Map<String, dynamic>,
      );
    } on Object {
      return null;
    }
  }

  @override
  Future<void> save(AuthSession s) async {
    await file.parent.create(recursive: true);
    await file.writeAsString(jsonEncode(s.toJson()), flush: true);
  }

  @override
  Future<void> clear() async {
    if (await file.exists()) await file.delete();
  }
}

/// The shared mybrevet account: login, and syncing FTP and training history
/// to `users/{uid}/prefs/kellerkind`. Also reads the body weight that
/// mybrevet keeps in `users/{uid}/prefs/leistung` (read only).
class AccountService extends ChangeNotifier {
  AccountService({
    required this.ftp,
    required this.history,
    required this.weightKg,
    FirebaseAuthClient? auth,
    FirestoreRest? firestore,
    SessionStore? sessions,
    this.localFile,
    this.pushDelay = const Duration(seconds: 2),
    DateTime Function()? clock,
  }) : auth = auth ?? FirebaseAuthClient(),
       firestore = firestore ?? FirestoreRest(),
       sessions = sessions ?? MemorySessionStore(),
       _now = clock ?? DateTime.now {
    ftp.addListener(_localChanged);
    history.addListener(_localChanged);
  }

  final ValueNotifier<int> ftp;
  final ValueNotifier<TrainingHistory> history;

  /// Body weight from mybrevet, null when unknown or signed out.
  final ValueNotifier<double?> weightKg;

  final FirebaseAuthClient auth;
  final FirestoreRest firestore;
  final SessionStore sessions;
  final RiderProfileFile? localFile;
  final Duration pushDelay;
  final DateTime Function() _now;

  AuthSession? _session;
  SyncState _state = SyncState.signedOut;
  String? _error;
  DateTime _updatedAt = DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
  bool _applying = false;
  Timer? _pushTimer;

  AuthSession? get session => _session;
  bool get signedIn => _session != null;
  String? get email => _session?.email;
  SyncState get state => _state;

  /// Last sync problem, German, or null.
  String? get error => _error;

  String get _docPath => 'users/${_session!.uid}/prefs/kellerkind';

  /// Loads the local profile and a remembered login, then syncs.
  Future<void> init() async {
    final local = await localFile?.load();
    if (local != null) _apply(local);
    _session = await sessions.load();
    if (_session != null) await sync();
    notifyListeners();
  }

  Future<void> signIn(String email, String password) async =>
      _start(await auth.signIn(email, password));

  Future<void> signUp(String email, String password) async =>
      _start(await auth.signUp(email, password));

  Future<void> sendPasswordReset(String email) => auth.sendPasswordReset(email);

  /// Changes the password of the signed-in account (also for mybrevet).
  /// Checks [currentPassword] by signing in again, as Firebase requires a
  /// fresh login for this.
  Future<void> changePassword(
    String currentPassword,
    String newPassword,
  ) async {
    final mail = _session?.email;
    if (_session == null || mail == null) {
      throw const AuthException('NOT_SIGNED_IN', 'Nicht angemeldet.');
    }
    if (newPassword.length < 6) {
      throw AuthException('WEAK_PASSWORD', authMessage('WEAK_PASSWORD'));
    }
    final fresh = await auth.signIn(mail, currentPassword);
    final updated = await auth.changePassword(fresh, newPassword);
    _session = updated;
    await sessions.save(updated);
    notifyListeners();
  }

  Future<void> signOut() async {
    _pushTimer?.cancel();
    _session = null;
    _state = SyncState.signedOut;
    _error = null;
    weightKg.value = null;
    await sessions.clear();
    notifyListeners();
  }

  Future<void> _start(AuthSession s) async {
    _session = s;
    await sessions.save(s);
    await sync();
  }

  /// A valid ID token, refreshed shortly before it expires.
  Future<String> _token() async {
    var s = _session!;
    if (s.expiresWithin(const Duration(minutes: 5), _now())) {
      try {
        s = await auth.refresh(s);
      } on AuthException catch (e) {
        if (e.code != 'NETWORK') await signOut();
        rethrow;
      }
      _session = s;
      await sessions.save(s);
    }
    return s.idToken;
  }

  /// Merges the cloud profile with the local one and writes the result back.
  /// FTP: the more recently changed side wins. History: union of both.
  Future<void> sync() async {
    if (_session == null) return;
    _setState(SyncState.syncing);
    try {
      final token = await _token();
      final uid = _session!.uid;
      final cloudJson = await firestore.get(_docPath, token);
      final leistung = await firestore.get('users/$uid/prefs/leistung', token);

      final local = _current();
      final cloud = cloudJson == null ? null : RiderProfile.fromJson(cloudJson);
      final newer = cloud != null && cloud.updatedAt.isAfter(local.updatedAt)
          ? cloud
          : local;
      final merged = RiderProfile(
        ftp: newer.ftp,
        history: cloud == null
            ? local.history
            : mergeHistories(local.history, cloud.history),
        updatedAt: newer.updatedAt,
      );
      _apply(merged);
      await localFile?.save(merged);

      final rider = leistung?['rider'];
      final kg = rider is Map ? rider['riderKg'] : null;
      weightKg.value = kg is num && kg > 20 && kg < 250 ? kg.toDouble() : null;

      final changed =
          cloud == null ||
          cloud.ftp != merged.ftp ||
          cloud.history.rides.length != merged.history.rides.length;
      if (changed) await _push(merged);
      _error = null;
      _setState(SyncState.synced);
    } on Object catch (e) {
      _fail(e);
    }
  }

  RiderProfile _current() => RiderProfile(
    ftp: ftp.value,
    history: history.value,
    updatedAt: _updatedAt,
  );

  void _apply(RiderProfile p) {
    _applying = true;
    ftp.value = p.ftp;
    history.value = p.history;
    _updatedAt = p.updatedAt;
    _applying = false;
  }

  void _localChanged() {
    if (_applying) return;
    _updatedAt = _now().toUtc();
    final p = _current();
    unawaited(localFile?.save(p));
    if (_session == null) return;
    _pushTimer?.cancel();
    _pushTimer = Timer(pushDelay, () => unawaited(_pushSafely()));
  }

  Future<void> _pushSafely() async {
    if (_session == null) return;
    _setState(SyncState.syncing);
    try {
      await _push(_current());
      _error = null;
      _setState(SyncState.synced);
    } on Object catch (e) {
      _fail(e);
    }
  }

  Future<void> _push(RiderProfile p) async {
    await firestore.set(_docPath, await _token(), {
      'profile': p.profileFields(),
      'history': p.historyFields(),
      'updatedAt': FirestoreTimestamp(p.updatedAt),
    });
  }

  void _fail(Object e) {
    _error = switch (e) {
      AuthException(:final message) => message,
      FirestoreException(status: 403) => 'Kein Zugriff auf das Konto. Sind die Firestore-Regeln aus mybrevet veröffentlicht?',
      FirestoreException(:final status) =>
        'Speichern fehlgeschlagen ($status).',
      SocketException() ||
      http.ClientException() => 'Keine Verbindung zum Server.',
      _ => 'Abgleich fehlgeschlagen.',
    };
    _setState(_session == null ? SyncState.signedOut : SyncState.error);
  }

  void _setState(SyncState s) {
    _state = s;
    notifyListeners();
  }

  @override
  void dispose() {
    _pushTimer?.cancel();
    ftp.removeListener(_localChanged);
    history.removeListener(_localChanged);
    super.dispose();
  }
}
