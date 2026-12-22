import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kellerkind/account/account_service.dart';
import 'package:kellerkind/account/firebase_auth_client.dart';
import 'package:kellerkind/account/firestore_rest.dart';
import 'package:kellerkind/app_state.dart';
import 'package:kellerkind/coach/history.dart';
import 'package:kellerkind/settings/app_settings.dart';
import 'package:kellerkind/theme/kellerkind_theme.dart';
import 'package:kellerkind/ui/routes/rider/route_camera.dart';
import 'package:kellerkind/ui/routes/scene_theme.dart';
import 'package:kellerkind/ui/settings_screen.dart';
import 'package:kellerkind/update/app_version.dart';
import 'package:kellerkind/update/update_controller.dart';
import 'package:kellerkind/update/update_service.dart';
import 'package:material_ui/material_ui.dart';

final _info = UpdateInfo(
  version: AppVersion.tryParse('1.0.9')!,
  downloadUrl: Uri.parse('https://example.com/setup.exe'),
  assetName: 'kellerkind-setup-1.0.9.exe',
);

class _FakeUpdates extends UpdateService {
  _FakeUpdates(this.result, {this.fail = false})
    : super(currentVersion: '1.0.7');
  UpdateInfo? result;
  bool fail;
  int checks = 0;
  @override
  bool get enabled => true;
  @override
  Future<UpdateInfo?> check() async {
    checks++;
    if (fail) throw const HttpException('GitHub antwortet mit 503');
    return result;
  }
}

/// Firebase auth endpoints: sign-in checks the password, update sets it.
class _FakeAuth {
  String password = 'alt123';
  final calls = <String>[];

  late final client = MockClient((req) async {
    final url = req.url.toString();
    final b = url.contains('identitytoolkit')
        ? jsonDecode(req.body) as Map<String, dynamic>
        : const <String, dynamic>{};
    if (url.contains('accounts:signInWithPassword')) {
      calls.add('signIn');
      if (b['password'] != password) {
        return http.Response(
          jsonEncode({
            'error': {'message': 'INVALID_LOGIN_CREDENTIALS'},
          }),
          400,
        );
      }
      return http.Response(
        jsonEncode({
          'localId': 'anna',
          'email': b['email'],
          'idToken': 'id-fresh',
          'refreshToken': 'r-fresh',
          'expiresIn': '3600',
        }),
        200,
      );
    }
    if (url.contains('accounts:update')) {
      calls.add('update');
      expect(b['idToken'], 'id-fresh');
      password = b['password'] as String;
      return http.Response(
        jsonEncode({
          'localId': 'anna',
          'idToken': 'id-new',
          'refreshToken': 'r-new',
          'expiresIn': '3600',
        }),
        200,
      );
    }
    if (url.contains('firestore.googleapis.com')) {
      return req.method == 'GET'
          ? http.Response('{}', 404)
          : http.Response(req.body, 200);
    }
    return http.Response('{}', 404);
  });
}

void main() {
  group('AppSettings', () {
    test('saves changes and reads them back', () async {
      final dir = await Directory.systemTemp.createTemp('kk-settings');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/settings.json');

      final a = AppSettings(file: file);
      expect(a.autoUpdateCheck.value, isTrue);
      a.autoUpdateCheck.value = false;
      a.routeTheme.value = RouteTheme.night;
      a.routeCamera.value = RouteCamera.thirdPerson;
      await a.saved;

      final b = AppSettings(file: file);
      await b.load();
      expect(b.autoUpdateCheck.value, isFalse);
      expect(b.routeTheme.value, RouteTheme.night);
      expect(b.routeCamera.value, RouteCamera.thirdPerson);
    });

    test('a broken file keeps the defaults', () async {
      final dir = await Directory.systemTemp.createTemp('kk-settings');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/settings.json')..writeAsStringSync('{x');
      final s = AppSettings(file: file);
      await s.load();
      expect(s.autoUpdateCheck.value, isTrue);
    });
  });

  group('UpdateController', () {
    test('reports up to date, available and failures', () async {
      final service = _FakeUpdates(null);
      final c = UpdateController(service: service);
      await c.check();
      expect(c.phase, UpdatePhase.upToDate);
      expect(c.lastChecked, isNotNull);
      expect(c.showNotice, isFalse);

      service.result = _info;
      await c.check();
      expect(c.phase, UpdatePhase.available);
      expect(c.showNotice, isTrue);
      c.hideNotice();
      expect(c.showNotice, isFalse);

      service.fail = true;
      await c.check();
      expect(c.phase, UpdatePhase.failed);
      expect(c.error, contains('503'));
    });

    test('a quiet check (on start) hides failures', () async {
      final c = UpdateController(service: _FakeUpdates(null, fail: true));
      await c.check(quiet: true);
      expect(c.phase, UpdatePhase.idle);
      expect(c.error, isNull);
    });
  });

  test('changePassword signs in again, then stores the new tokens', () async {
    final fake = _FakeAuth();
    final sessions = MemorySessionStore();
    final account = AccountService(
      ftp: ValueNotifier(200),
      history: ValueNotifier(TrainingHistory(const [])),
      weightKg: ValueNotifier(null),
      auth: FirebaseAuthClient(httpClient: fake.client),
      firestore: FirestoreRest(httpClient: fake.client),
      sessions: sessions,
    );
    await expectLater(
      account.changePassword('alt123', 'neu456'),
      throwsA(isA<AuthException>()),
    );

    // Signed in: wrong current password is refused, right one works.
    await account.signIn('anna@example.org', 'alt123');
    expect(account.signedIn, isTrue);
    await expectLater(
      account.changePassword('falsch', 'neu456'),
      throwsA(
        isA<AuthException>().having(
          (e) => e.message,
          'message',
          'E-Mail oder Passwort stimmt nicht.',
        ),
      ),
    );
    await expectLater(
      account.changePassword('alt123', 'kurz'),
      throwsA(isA<AuthException>()),
    );
    await account.changePassword('alt123', 'neu456');
    expect(fake.password, 'neu456');
    expect((await sessions.load())!.refreshToken, 'r-new');
    expect(account.session!.idToken, 'id-new');
  });

  testWidgets('settings screen shows every section and checks for updates', (
    tester,
  ) async {
    final service = _FakeUpdates(_info);
    final app = AppState(updates: UpdateController(service: service));
    await tester.binding.setSurfaceSize(const Size(1000, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: kellerkindTheme(),
        home: SettingsScreen(app: app),
      ),
    );

    for (final label in [
      'KONTO & ANMELDUNG',
      'TRAINING',
      'STRAVA',
      'GERÄTE',
      'UPDATES',
      'ÜBER KELLERKIND',
    ]) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    expect(find.text('Nicht angemeldet'), findsOneWidget);
    expect(find.text('200 W'), findsOneWidget);
    expect(find.text('1.0.7'), findsOneWidget);
    expect(find.text('Noch nicht geprüft'), findsOneWidget);

    await tester.tap(find.text('Nach Updates suchen'));
    await tester.pump();
    await tester.pump();
    expect(service.checks, 1);
    expect(find.text('Version 1.0.9 ist verfügbar'), findsOneWidget);
    expect(find.text('Version 1.0.9 installieren'), findsOneWidget);

    await tester.tap(find.byType(Switch));
    await tester.pump();
    expect(app.settings.autoUpdateCheck.value, isFalse);

    // FTP is editable here too.
    await tester.tap(find.text('Ändern'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '245');
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    expect(app.ftp.value, 245);
    expect(find.text('245 W'), findsOneWidget);
  });
}
