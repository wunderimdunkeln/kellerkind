import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kellerkind/app_state.dart';
import 'package:kellerkind/export/strava/strava_client.dart';
import 'package:kellerkind/export/strava/strava_config.dart';
import 'package:kellerkind/export/strava/strava_token.dart';
import 'package:kellerkind/export/strava_exporter.dart';
import 'package:kellerkind/routes/environment/environment_loader.dart';
import 'package:kellerkind/routes/strava_routes.dart';
import 'package:kellerkind/ui/routes/route_elevation.dart';
import 'package:kellerkind/ui/routes/route_hud.dart';
import 'package:kellerkind/ui/routes/route_ride_screen.dart';
import 'package:kellerkind/ui/routes/route_scene.dart';
import 'package:kellerkind/ui/routes/routes_screen.dart';
import 'package:kellerkind/ui/training/hud_layout.dart';
import 'package:kellerkind/ui/training/ride_controls.dart';
import 'package:material_ui/material_ui.dart';

import '../overlay_test.dart' show FakeWindow;
import 'route_fixtures.dart';
import 'tile_fixtures.dart';

http.Response _json(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

Map<String, dynamic> _activity(
  int id,
  String name, {
  String type = 'Ride',
  double distance = 10000,
  bool trainer = false,
  bool track = true,
}) => {
  'id': id,
  'name': name,
  'sport_type': type,
  'start_date': '2026-08-01T08:00:00Z',
  'moving_time': 3000,
  'distance': distance,
  'total_elevation_gain': 180.0,
  'trainer': trainer,
  'start_latlng': track ? [48.0, 11.0] : <double>[],
};

/// Answers like Strava and notes the requested paths.
class _Strava {
  final List<Uri> asked = [];
  int routesStatus = 200;

  Future<http.Response> call(http.Request r) async {
    asked.add(r.url);
    final s = hillStreams();
    switch (r.url.path) {
      case '/api/v3/athlete/activities':
        return _json([
          _activity(1, 'Hausrunde'),
          _activity(2, 'Waldlauf', type: 'Run'),
          _activity(3, 'Rolle', trainer: true, distance: 30000),
          _activity(4, 'Zwift', type: 'VirtualRide'),
          _activity(6, 'Kellerkind', track: false),
        ]);
      case '/api/v3/athletes/7/routes':
        return _json([
          {
            'id': 2,
            'id_str': '3312345678901234567',
            'name': 'Passrunde',
            'type': 1,
            'distance': 10000.0,
            'elevation_gain': 180.0,
          },
          {'id': 5, 'name': 'Laufrunde', 'type': 2, 'distance': 9000.0},
        ], routesStatus);
      case '/api/v3/activities/1/streams':
        return _json({
          'distance': {'data': s.distance},
          'altitude': {'data': s.altitude},
          'latlng': {'data': s.track},
        });
      case '/api/v3/routes/3312345678901234567/streams':
        return _json([
          {'type': 'latlng', 'data': s.track},
          {'type': 'distance', 'data': s.distance},
          {'type': 'altitude', 'data': s.altitude},
        ]);
      default:
        return _json({'message': 'Not Found'}, 404);
    }
  }
}

StravaClient _client(_Strava strava, {bool connected = true}) => StravaClient(
  config: const StravaConfig(clientId: '1', clientSecret: 's'),
  tokenStore: MemoryTokenStore(
    connected
        ? StravaToken(
            accessToken: 'a',
            refreshToken: 'r',
            expiresAt: DateTime.now().add(const Duration(hours: 5)),
            athleteId: 7,
          )
        : null,
  ),
  httpClient: MockClient(strava.call),
);

void main() {
  test('lists rides without runs and indoor rides', () async {
    final source = StravaRoutes(_client(_Strava()));
    final page = await source.list(RouteKind.activity);
    expect(page.routes.map((r) => r.name), ['Hausrunde']);
    expect(page.hasMore, isFalse);
  });

  test('saved routes: long ids and the list form of the streams', () async {
    final strava = _Strava();
    final source = StravaRoutes(_client(strava));
    final page = await source.list(RouteKind.saved);
    expect(page.routes.single.name, 'Passrunde');
    final r = await source.load(page.routes.single);
    expect(r.id, 'r3312345678901234567');
    expect(r.gainM, closeTo(180, 4));
    expect(r.climbs, hasLength(1));
  });

  test('activity streams ask only for what is needed', () async {
    final strava = _Strava();
    final source = StravaRoutes(_client(strava));
    final page = await source.list(RouteKind.activity);
    final r = await source.load(page.routes.first);
    expect(r.lengthM, closeTo(10000, 0.01));
    expect(
      strava.asked.last.queryParameters['keys'],
      'distance,altitude,latlng',
    );
  });

  test('missing permission says what to do', () async {
    final strava = _Strava()..routesStatus = 401;
    await expectLater(
      StravaRoutes(_client(strava)).list(RouteKind.saved),
      throwsA(
        isA<StravaException>().having(
          (e) => e.message,
          'message',
          contains('neu verbinden'),
        ),
      ),
    );
  });

  AppState appWith(_Strava strava, {bool connected = true}) => AppState(
    strava: StravaExporter(_client(strava, connected: connected)),
    overlayWindow: FakeWindow(),
  );

  Future<void> pump(WidgetTester tester, Widget home) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: home));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('from the list to the ride', (tester) async {
    await pump(tester, RoutesScreen(app: appWith(_Strava())));
    expect(find.text('Waldlauf'), findsNothing);
    await tester.tap(find.text('Hausrunde'));
    await tester.pumpAndSettle();
    expect(find.text('Strecke fahren'), findsOneWidget);
    expect(find.text('Steilste Stelle'.toUpperCase()), findsOneWidget);
    await tester.tap(find.text('Strecke fahren'));
    await tester.pumpAndSettle();
    expect(find.byType(RouteScene), findsOneWidget);
    expect(find.text('Start'), findsOneWidget);
  });

  testWidgets('opening a route puts it on the roads of the map', (
    tester,
  ) async {
    final app = AppState(
      strava: StravaExporter(_client(_Strava())),
      overlayWindow: FakeWindow(),
      environmentSource: EnvironmentSource(
        client: MockClient((r) async {
          if (r.url.host == 'tiles.mapterhorn.com') {
            return http.Response('', 404);
          }
          final p = r.url.pathSegments;
          final id = (
            z: int.parse(p[p.length - 3]),
            x: int.parse(p[p.length - 2]),
            y: int.parse(p.last.split('.').first),
          );
          return http.Response.bytes(
            writeTile(id, [
              mapLine(
                'transportation',
                {'class': 'minor'},
                [spot(4, -50), spot(4, 1000)],
              ),
            ]),
            200,
          );
        }),
      ),
    );
    await pump(tester, RoutesScreen(app: app));
    await tester.tap(find.text('Hausrunde'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('angeglichen'), findsOneWidget);
    // The matching runs in a real isolate.
    for (var i = 0; i < 50; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 50));
      if (find.text('Strecke fahren').evaluate().isNotEmpty) break;
    }
    final route = tester.widget<RouteDetails>(find.byType(RouteDetails)).route;
    expect(route.roadShare, inExclusiveRange(0.05, 0.2));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the theme is chosen before the start and kept', (tester) async {
    final app = appWith(_Strava());
    RouteTheme shown() =>
        tester.widget<RouteScene>(find.byType(RouteScene)).theme;
    await pump(tester, RouteRideScreen(app: app, route: hillRoute()));
    expect(shown(), RouteTheme.clear);
    await tester.tap(find.text('Belleville'));
    await tester.pump();
    expect(shown(), RouteTheme.belleville);
    expect(app.settings.routeTheme.value, RouteTheme.belleville);
    await tester.tap(find.text('Start'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Nachtfahrt'), findsNothing);
    expect(shown(), RouteTheme.belleville);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the camera is chosen before the start, C switches it', (
    tester,
  ) async {
    final app = appWith(_Strava());
    RouteCamera shown() =>
        tester.widget<RouteScene>(find.byType(RouteScene)).camera;
    await pump(tester, RouteRideScreen(app: app, route: hillRoute()));
    expect(shown(), RouteCamera.firstPerson);
    await tester.tap(find.text('3rd Person'));
    await tester.pump();
    expect(shown(), RouteCamera.thirdPerson);
    await tester.tap(find.text('Start'));
    app.devices.handleBikeData(power: 250, cadence: 90, speed: 30);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
    await tester.pump();
    expect(shown(), RouteCamera.firstPerson);
    expect(app.settings.routeCamera.value, RouteCamera.firstPerson);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the start card fits into a low window', (tester) async {
    tester.view.physicalSize = const Size(800, 400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: RouteRideScreen(app: appWith(_Strava()), route: hillRoute()),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(tester.getRect(find.text('Start')).bottom, lessThan(400));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('not connected: offers to connect', (tester) async {
    await pump(tester, RoutesScreen(app: appWith(_Strava(), connected: false)));
    expect(find.text('Mit Strava verbinden'), findsOneWidget);
  });

  testWidgets('ride screen in every view and overlay', (tester) async {
    final app = appWith(_Strava());
    await pump(tester, RouteRideScreen(app: app, route: hillRoute()));
    await tester.tap(find.text('Start'));
    app.devices.handleBikeData(power: 250, cadence: 90, speed: 30);
    // The player's clock is a real stopwatch, so only the layout is tested
    // here; route_player_test covers the ride itself.
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('STEIGUNG'), findsOneWidget);
    expect(find.byType(RouteElevation), findsOneWidget);
    expect(find.text('100 %'), findsWidgets);

    app.settings.hud.style = HudStyle.minimal;
    await tester.pump();
    expect(find.text('STEIGUNG'), findsNothing);
    expect(tester.takeException(), isNull);

    await app.overlay.enter();
    await tester.pump();
    expect(find.byType(RouteScene), findsNothing, reason: 'video behind');
    app.overlay.setTransparent(false);
    await tester.pump();
    expect(find.byType(RouteScene), findsOneWidget);

    await app.overlay.enterCompact();
    tester.view.physicalSize = const Size(480, 270);
    await tester.pump();
    expect(find.byType(RouteCompactHud), findsOneWidget);
    expect(find.byType(CompactControls), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  // On Windows the bar has the overlay buttons too; with them it was wider
  // than a small window and the stop button was cut off.
  testWidgets('the control bar fits into a narrow window', (tester) async {
    final app = AppState(overlayWindow: FakeWindow());
    await pump(tester, RouteRideScreen(app: app, route: hillRoute()));
    tester.view.physicalSize = const Size(800, 600);
    await tester.pump();
    expect(app.overlay.supported, isTrue);
    expect(tester.takeException(), isNull);
    final stop = tester.getRect(find.byIcon(Icons.stop));
    expect(stop.right, lessThan(800));
    await tester.tap(find.byIcon(Icons.stop));
    await tester.pumpWidget(const SizedBox());
  });
}
