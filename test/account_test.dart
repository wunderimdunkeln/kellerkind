import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kellerkind/account/account_service.dart';
import 'package:kellerkind/account/firebase_auth_client.dart';
import 'package:kellerkind/account/firestore_rest.dart';
import 'package:kellerkind/account/rider_profile.dart';
import 'package:kellerkind/workouts/workout.dart';
import 'package:kellerkind/coach/history.dart';
import 'package:material_ui/material_ui.dart';

CompletedRide ride(String date, String id) => CompletedRide(
  date: DateTime.parse(date),
  workoutId: id,
  category: WorkoutCategory.sweetspot,
  durationSec: 3600,
  tss: 70,
  level: 4,
  feeling: RideFeeling.moderate,
);

/// Fake Firebase: auth endpoints plus an in-memory Firestore.
class FakeFirebase {
  final docs = <String, Map<String, dynamic>>{};
  final writes = <String>[];
  int firestoreStatus = 200;

  late final client = MockClient((req) async {
    final url = req.url.toString();
    if (url.contains('accounts:signInWithPassword')) {
      final b = jsonDecode(req.body) as Map<String, dynamic>;
      if (b['password'] != 'geheim') {
        return http.Response(
          jsonEncode({
            'error': {'code': 400, 'message': 'INVALID_LOGIN_CREDENTIALS'},
          }),
          400,
        );
      }
      return http.Response(
        jsonEncode({
          'localId': 'anna',
          'email': b['email'],
          'idToken': 'id-1',
          'refreshToken': 'r-1',
          'expiresIn': '3600',
        }),
        200,
      );
    }
    if (url.contains('securetoken.googleapis.com')) {
      return http.Response(
        jsonEncode({
          'id_token': 'id-2',
          'refresh_token': 'r-2',
          'expires_in': '3600',
          'user_id': 'anna',
        }),
        200,
      );
    }
    if (url.contains('firestore.googleapis.com')) {
      expect(req.headers['Authorization'], startsWith('Bearer id-'));
      if (firestoreStatus != 200) {
        return http.Response(
          jsonEncode({
            'error': {'message': 'Missing or insufficient permissions.'},
          }),
          firestoreStatus,
        );
      }
      final path = req.url.path.split('/documents/').last;
      if (req.method == 'GET') {
        final d = docs[path];
        if (d == null) return http.Response('{}', 404);
        return http.Response(jsonEncode({'fields': encodeFields(d)}), 200);
      }
      if (req.method == 'PATCH') {
        writes.add(path);
        final b = jsonDecode(req.body) as Map<String, dynamic>;
        docs[path] = decodeFields(b['fields'] as Map<String, dynamic>);
        return http.Response(req.body, 200);
      }
    }
    return http.Response('not found', 404);
  });
}

void main() {
  group('Firestore codec', () {
    test('round trip of nested values', () {
      final data = <String, Object?>{
        'i': 230,
        'd': 72.5,
        's': 'x',
        'b': true,
        'n': null,
        'l': [
          1,
          'a',
          <String, Object?>{'k': 2.0},
        ],
        'm': <String, Object?>{'ftp': 250},
      };
      expect(decodeFields(encodeFields(data)), data);
      expect(encodeValue(230), {'integerValue': '230'});
    });
  });

  group('FirebaseAuthClient', () {
    test('signs in and maps errors to German', () async {
      final fb = FakeFirebase();
      final auth = FirebaseAuthClient(httpClient: fb.client);
      final s = await auth.signIn(' anna@example.org ', 'geheim');
      expect(s.uid, 'anna');
      expect(s.refreshToken, 'r-1');
      await expectLater(
        auth.signIn('anna@example.org', 'falsch'),
        throwsA(
          isA<AuthException>().having(
            (e) => e.message,
            'message',
            'E-Mail oder Passwort stimmt nicht.',
          ),
        ),
      );
    });
  });

  test('mergeHistories keeps every ride once', () {
    final a = TrainingHistory([
      ride('2026-12-01T18:00:00Z', 'a'),
      ride('2026-12-03T18:00:00Z', 'b'),
    ]);
    final b = TrainingHistory([
      ride('2026-12-03T18:00:00Z', 'b'),
      ride('2026-12-05T18:00:00Z', 'c'),
    ]);
    expect(mergeHistories(a, b).rides.map((r) => r.workoutId), ['a', 'b', 'c']);
  });

  group('AccountService', () {
    late FakeFirebase fb;
    late AccountService account;
    late ValueNotifier<int> ftp;
    late ValueNotifier<TrainingHistory> history;
    var now = DateTime.utc(2026, 12, 18, 12);

    setUp(() {
      fb = FakeFirebase();
      ftp = ValueNotifier(200);
      history = ValueNotifier(TrainingHistory(const []));
      now = DateTime.utc(2026, 12, 18, 12);
      account = AccountService(
        ftp: ftp,
        history: history,
        weightKg: ValueNotifier(null),
        auth: FirebaseAuthClient(httpClient: fb.client, clock: () => now),
        firestore: FirestoreRest(httpClient: fb.client),
        pushDelay: Duration.zero,
        clock: () => now,
      );
    });

    test('first login uploads the local profile and reads weight', () async {
      fb.docs['users/anna/prefs/leistung'] = {
        'rider': {'riderKg': 72, 'powerW': 170},
        'profile': null,
      };
      ftp.value = 240;
      history.value = TrainingHistory([ride('2026-12-10T18:00:00Z', 'a')]);
      await account.signIn('anna@example.org', 'geheim');
      expect(account.state, SyncState.synced);
      expect(account.weightKg.value, 72);
      final doc = fb.docs['users/anna/prefs/kellerkind']!;
      expect(doc['profile'], {'ftp': 240});
      expect((doc['history'] as Map)['rides'], hasLength(1));
      expect(doc.keys, unorderedEquals(['profile', 'history', 'updatedAt']));
    });

    test('newer cloud profile wins, histories merge', () async {
      fb.docs['users/anna/prefs/kellerkind'] = {
        'profile': {'ftp': 265},
        'history': {
          'rides': [ride('2026-12-01T18:00:00Z', 'cloud').toJson()],
        },
        'updatedAt': '2026-12-17T10:00:00Z',
      };
      history.value = TrainingHistory([ride('2026-12-02T18:00:00Z', 'pc')]);
      // Local change happened before the cloud one.
      now = DateTime.utc(2026, 12, 16);
      ftp.value = 210;
      now = DateTime.utc(2026, 12, 18, 12);
      await account.signIn('anna@example.org', 'geheim');
      expect(ftp.value, 265);
      expect(history.value.rides.map((r) => r.workoutId), ['cloud', 'pc']);
      final rides =
          (fb.docs['users/anna/prefs/kellerkind']!['history'] as Map)['rides']
              as List;
      expect(rides, hasLength(2));
    });

    test('FTP change while signed in is pushed', () async {
      await account.signIn('anna@example.org', 'geheim');
      fb.writes.clear();
      ftp.value = 280;
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(fb.writes, ['users/anna/prefs/kellerkind']);
      expect(fb.docs['users/anna/prefs/kellerkind']!['profile'], {'ftp': 280});
    });

    test('expired ID token is refreshed', () async {
      await account.signIn('anna@example.org', 'geheim');
      now = now.add(const Duration(hours: 2));
      await account.sync();
      expect(account.session!.idToken, 'id-2');
      expect(account.state, SyncState.synced);
    });

    test('missing rules show a hint', () async {
      fb.firestoreStatus = 403;
      await account.signIn('anna@example.org', 'geheim');
      expect(account.state, SyncState.error);
      expect(account.error, contains('Firestore-Regeln'));
    });

    test('sign out forgets the login', () async {
      await account.signIn('anna@example.org', 'geheim');
      await account.signOut();
      expect(account.signedIn, isFalse);
      expect(await account.sessions.load(), isNull);
    });
  });
}
