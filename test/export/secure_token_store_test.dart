import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kellerkind/export/strava/secure_token_store.dart';
import 'package:kellerkind/export/strava/strava_token.dart';

class FakeSecrets implements SecretStorage {
  final Map<String, String> values = {};
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String value) async => values[key] = value;
  @override
  Future<void> delete(String key) async => values.remove(key);
}

final token = StravaToken(
  accessToken: 'a',
  refreshToken: 'r',
  expiresAt: DateTime.utc(2030),
  athleteName: 'Markus K',
);

void main() {
  late Directory dir;
  setUp(() async => dir = await Directory.systemTemp.createTemp('kk'));
  tearDown(() => dir.delete(recursive: true));

  test('stores the token in secret storage, not in a file', () async {
    final secrets = FakeSecrets();
    final legacy = File('${dir.path}/strava_default.json');
    final store = SecureTokenStore(
      key: 'strava_default',
      legacyFile: legacy,
      storage: secrets,
    );
    await store.save(token);
    expect(secrets.values['strava_default'], contains('"r"'));
    expect(await legacy.exists(), isFalse);
    expect((await store.load())!.athleteName, 'Markus K');
    await store.clear();
    expect(await store.load(), isNull);
  });

  test('moves an old plaintext token over and deletes the file', () async {
    final legacy = File('${dir.path}/strava_default.json');
    await FileTokenStore(legacy).save(token);
    final secrets = FakeSecrets();
    final store = SecureTokenStore(
      key: 'strava_default',
      legacyFile: legacy,
      storage: secrets,
    );
    final loaded = await store.load();
    expect(loaded!.refreshToken, 'r');
    expect(await legacy.exists(), isFalse);
    expect(secrets.values, contains('strava_default'));
  });
}
