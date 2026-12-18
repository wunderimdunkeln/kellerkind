import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'strava_token.dart';

/// Minimal key/value interface so tests can run without the OS keystore.
abstract class SecretStorage {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

/// The operating system's protected storage: on Windows encrypted with
/// DPAPI for the current Windows user, on iPad/macOS the Keychain.
class OsSecretStorage implements SecretStorage {
  OsSecretStorage([FlutterSecureStorage? storage])
    : _s = storage ?? const FlutterSecureStorage();
  final FlutterSecureStorage _s;

  @override
  Future<String?> read(String key) => _s.read(key: key);
  @override
  Future<void> write(String key, String value) =>
      _s.write(key: key, value: value);
  @override
  Future<void> delete(String key) => _s.delete(key: key);
}

/// Keeps the Strava token in [SecretStorage] instead of a readable JSON
/// file. A token from an older version in [legacyFile] is moved over on
/// first load and the plaintext file deleted.
class SecureTokenStore implements StravaTokenStore {
  SecureTokenStore({required this.key, this.legacyFile, SecretStorage? storage})
    : _storage = storage ?? OsSecretStorage();

  final String key;
  final File? legacyFile;
  final SecretStorage _storage;

  @override
  Future<StravaToken?> load() async {
    await _migrate();
    final raw = await _storage.read(key);
    if (raw == null) return null;
    try {
      return StravaToken.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } on Object {
      return null; // unreadable: treat as not connected
    }
  }

  @override
  Future<void> save(StravaToken token) =>
      _storage.write(key, jsonEncode(token.toJson()));

  @override
  Future<void> clear() async {
    await _storage.delete(key);
    await _deleteLegacy();
  }

  Future<void> _migrate() async {
    final file = legacyFile;
    if (file == null || !await file.exists()) return;
    final old = await FileTokenStore(file).load();
    if (old != null && await _storage.read(key) == null) await save(old);
    await _deleteLegacy();
  }

  Future<void> _deleteLegacy() async {
    final file = legacyFile;
    if (file != null && await file.exists()) await file.delete();
  }
}
