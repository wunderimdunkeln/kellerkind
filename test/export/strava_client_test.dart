import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kellerkind/export/strava/strava_client.dart';
import 'package:kellerkind/export/strava/strava_config.dart';
import 'package:kellerkind/export/strava/strava_token.dart';

const config = StravaConfig(clientId: '123', clientSecret: 'shh');
final now = DateTime.utc(2026, 12, 18, 12);

StravaToken token({Duration validFor = const Duration(hours: 5)}) =>
    StravaToken(
      accessToken: 'old-access',
      refreshToken: 'refresh-1',
      expiresAt: now.add(validFor),
      athleteId: 7,
      athleteName: 'Markus K',
    );

StravaClient client(MockClientHandler handler, {StravaTokenStore? store}) =>
    StravaClient(
      config: config,
      tokenStore: store ?? MemoryTokenStore(token()),
      httpClient: MockClient(handler),
      clock: () => now,
      pollInterval: Duration.zero,
    );

http.Response json(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);

void main() {
  test('rejected code exchange shows the reason in browser and app', () async {
    final store = MemoryTokenStore();
    final c = client(
      (_) async => json({
        'message': 'Bad Request',
        'errors': [
          {
            'resource': 'Application',
            'field': 'client_secret',
            'code': 'invalid',
          },
        ],
      }, 400),
      store: store,
    );
    late String page;
    late int status;
    await expectLater(
      c.connect(
        openUrl: (url) async {
          final q = url.queryParameters;
          final back = Uri.parse(q['redirect_uri']!).replace(
            queryParameters: {
              'state': q['state'],
              'code': 'c',
              'scope': 'read,activity:write',
            },
          );
          final http = HttpClient();
          final res = await (await http.getUrl(back)).close();
          status = res.statusCode;
          page = await res.transform(utf8.decoder).join();
          http.close();
          return true;
        },
      ),
      throwsA(
        isA<StravaException>().having(
          (e) => e.message,
          'message',
          contains('client_secret invalid'),
        ),
      ),
    );
    expect(status, 400);
    expect(page, contains('Fehler'));
    expect(page, isNot(contains('Verbunden')));
    expect(await store.load(), isNull);
  });

  test('with a token service the secret is never sent', () async {
    const cfg = StravaConfig(
      clientId: '123',
      tokenUrl: 'https://kk.example.workers.dev/token',
    );
    expect(cfg.isConfigured, isTrue);
    final store = MemoryTokenStore(token(validFor: Duration.zero));
    final c = StravaClient(
      config: cfg,
      tokenStore: store,
      clock: () => now,
      httpClient: MockClient((req) async {
        expect(req.url.toString(), 'https://kk.example.workers.dev/token');
        expect(req.bodyFields, {
          'grant_type': 'refresh_token',
          'refresh_token': 'refresh-1',
        });
        return json({
          'access_token': 'new',
          'refresh_token': 'refresh-2',
          'expires_at': now.millisecondsSinceEpoch ~/ 1000 + 21600,
        });
      }),
    );
    expect((await c.validToken())!.accessToken, 'new');
  });

  test('not configured without secret and token service', () {
    expect(const StravaConfig(clientId: '1').isConfigured, isFalse);
  });

  test('client credentials are trimmed', () {
    const cfg = StravaConfig(clientId: ' 123\n', clientSecret: 'abc\r\n');
    expect(cfg.clientId, '123');
    expect(cfg.clientSecret, 'abc');
  });

  test('authorize URL asks for activity:write', () {
    final url = client((_) async => json({})).authorizeUrl(
      redirectUri: Uri.parse('http://127.0.0.1:1234/strava-callback'),
      state: 'xyz',
    );
    expect(url.host, 'www.strava.com');
    expect(url.path, '/oauth/authorize');
    expect(url.queryParameters['scope'], 'activity:write,activity:read_all');
    expect(url.queryParameters['client_id'], '123');
    expect(url.queryParameters['state'], 'xyz');
  });

  test('connect runs the loopback flow and stores the token', () async {
    final store = MemoryTokenStore();
    final c = client((req) async {
      expect(req.url.path, '/oauth/token');
      expect(req.bodyFields['code'], 'the-code');
      expect(req.bodyFields['client_secret'], 'shh');
      return json({
        'access_token': 'a',
        'refresh_token': 'r',
        'expires_at': now.millisecondsSinceEpoch ~/ 1000 + 21600,
        'athlete': {'id': 7, 'firstname': 'Markus', 'lastname': 'K'},
      });
    }, store: store);

    final t = await c.connect(
      openUrl: (url) async {
        // Play the browser: Strava redirects back to our loopback server.
        final q = url.queryParameters;
        final back = Uri.parse(q['redirect_uri']!).replace(
          queryParameters: {
            'state': q['state'],
            'code': 'the-code',
            'scope': 'read,activity:write',
          },
        );
        final http = HttpClient();
        final res = await (await http.getUrl(back)).close();
        expect(res.statusCode, 200);
        http.close();
        return true;
      },
    );
    expect(t.athleteName, 'Markus K');
    expect((await store.load())!.accessToken, 'a');
  });

  test('connect fails when upload permission was unticked', () async {
    final c = client((_) async => json({}), store: MemoryTokenStore());
    await expectLater(
      c.connect(
        openUrl: (url) async {
          final q = url.queryParameters;
          final back = Uri.parse(q['redirect_uri']!).replace(
            queryParameters: {
              'state': q['state'],
              'code': 'c',
              'scope': 'read',
            },
          );
          final http = HttpClient();
          await (await http.getUrl(back)).close();
          http.close();
          return true;
        },
      ),
      throwsA(isA<StravaException>()),
    );
  });

  test('lists activities page by page', () async {
    final pages = <String>[];
    final c = client((req) async {
      expect(req.url.path, '/api/v3/athlete/activities');
      expect(req.headers['Authorization'], startsWith('Bearer '));
      pages.add(req.url.queryParameters['page']!);
      final page = int.parse(req.url.queryParameters['page']!);
      final n = page == 1 ? 200 : 3;
      return json([
        for (var i = 0; i < n; i++) {'id': page * 1000 + i},
      ]);
    });
    final list = await c.listActivities(after: DateTime.utc(2026, 6, 1));
    expect(list, hasLength(203));
    expect(pages, ['1', '2']);
  });

  test('missing read permission asks to reconnect', () async {
    final c = client(
      (_) async => json({'message': 'Authorization Error'}, 401),
    );
    await expectLater(
      c.listActivities(after: DateTime.utc(2026)),
      throwsA(
        isA<StravaException>().having(
          (e) => e.message,
          'message',
          contains('neu verbinden'),
        ),
      ),
    );
  });

  test('refreshes an expiring token before use', () async {
    final store = MemoryTokenStore(token(validFor: const Duration(minutes: 1)));
    final c = client((req) async {
      expect(req.bodyFields['grant_type'], 'refresh_token');
      expect(req.bodyFields['refresh_token'], 'refresh-1');
      return json({
        'access_token': 'new-access',
        'refresh_token': 'refresh-2',
        'expires_at': now.millisecondsSinceEpoch ~/ 1000 + 21600,
      });
    }, store: store);
    final t = (await c.validToken())!;
    expect(t.accessToken, 'new-access');
    expect(t.athleteName, 'Markus K', reason: 'kept from old token');
    expect((await store.load())!.refreshToken, 'refresh-2');
  });

  test('revoked refresh token clears the connection', () async {
    final store = MemoryTokenStore(token(validFor: Duration.zero));
    final c = client(
      (_) async => json({'message': 'Bad Request'}, 400),
      store: store,
    );
    await expectLater(c.validToken(), throwsA(isA<StravaException>()));
    expect(await store.load(), isNull);
  });

  test(
    'upload posts the FIT file and polls until the activity exists',
    () async {
      var polls = 0;
      Map<String, String>? renamed;
      final c = client((req) async {
        expect(req.headers['Authorization'], 'Bearer old-access');
        if (req.method == 'PUT') {
          expect(req.url.path, '/api/v3/activities/555');
          renamed = req.bodyFields;
          return json({'id': 555});
        }
        if (req.method == 'POST') {
          expect(req.url.path, '/api/v3/uploads');
          final body = latin1.decode(req.bodyBytes);
          expect(body, contains('name="data_type"\r\n\r\nfit'));
          expect(body, contains('name="trainer"\r\n\r\n1'));
          expect(body, contains('name="name"\r\n\r\nSweet Spot'));
          expect(body, contains('filename="ride-1.fit"'));
          return json({
            'id': 99,
            'id_str': '99',
            'status': 'Your activity is still being processed.',
            'activity_id': null,
            'error': null,
          }, 201);
        }
        expect(req.url.path, '/api/v3/uploads/99');
        polls++;
        return json({
          'id': 99,
          'status': polls < 2 ? 'processing' : 'Your activity is ready.',
          'activity_id': polls < 2 ? null : 555,
          'error': null,
        });
      });
      final r = await c.uploadFit(
        [1, 2, 3],
        externalId: 'ride-1',
        name: 'Sweet Spot',
      );
      expect(r.activityId, 555);
      expect(r.activityUrl.toString(), 'https://www.strava.com/activities/555');
      expect(polls, 2);
      // Title is set again on the activity, Strava may ignore the upload's.
      expect(renamed, {'name': 'Sweet Spot'});
    },
  );

  test('a failed rename does not fail the upload', () async {
    final c = client((req) async {
      if (req.method == 'PUT') return json({'message': 'nope'}, 500);
      return json({'id': 1, 'activity_id': 7, 'error': null}, 201);
    });
    final r = await c.uploadFit([1], externalId: 'x', name: 'VO2 5x3');
    expect(r.activityId, 7);
  });

  test('duplicate upload reports the existing activity', () async {
    final c = client(
      (req) async => json({
        'id': 1,
        'activity_id': null,
        'error': 'ride-1.fit duplicate of activity 4242',
      }, 201),
    );
    await expectLater(
      c.uploadFit([1], externalId: 'ride-1'),
      throwsA(
        isA<StravaDuplicateException>().having(
          (e) => e.activityId,
          'activityId',
          4242,
        ),
      ),
    );
  });

  test('upload without connection fails clearly', () async {
    final c = client((_) async => json({}), store: MemoryTokenStore());
    await expectLater(
      c.uploadFit([1], externalId: 'x'),
      throwsA(isA<StravaException>()),
    );
  });

  test('file token store round-trips', () async {
    final dir = await Directory.systemTemp.createTemp('kk');
    final store = FileTokenStore(File('${dir.path}/sub/strava.json'));
    expect(await store.load(), isNull);
    await store.save(token());
    final t = (await store.load())!;
    expect(t.refreshToken, 'refresh-1');
    expect(t.expiresAt, token().expiresAt);
    expect(t.athleteName, 'Markus K');
    await store.clear();
    expect(await store.load(), isNull);
    await dir.delete(recursive: true);
  });
}
