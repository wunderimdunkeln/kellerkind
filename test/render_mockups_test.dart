// Renders the design mockups in docs/design/mockups/ as PNG files.
//
//   flutter test test/render_mockups_test.dart --dart-define=MOCKUPS=true
//
// Skipped in normal test runs.
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kellerkind/app_state.dart';
import 'package:kellerkind/ble/device_manager.dart';
import 'package:kellerkind/export/speed_profile.dart';
import 'package:kellerkind/routes/route_player.dart';
import 'package:kellerkind/player/hud_mapping.dart';
import 'package:kellerkind/player/workout_player.dart';
import 'package:kellerkind/routes/route_profile.dart';
import 'package:kellerkind/routes/workout_route.dart';
import 'package:kellerkind/theme/kellerkind_theme.dart';
import 'package:kellerkind/ui/design_preview.dart';
import 'package:kellerkind/ui/ride_screen.dart';
import 'package:kellerkind/ui/routes/route_hud.dart';
import 'package:kellerkind/ui/routes/route_ride_screen.dart';
import 'package:kellerkind/ui/routes/route_scene.dart';
import 'package:kellerkind/ui/routes/routes_screen.dart';
import 'package:kellerkind/ui/training/compact_hud.dart';
import 'package:kellerkind/ui/training/hud_data.dart';
import 'package:kellerkind/ui/training/hud_layout.dart';
import 'package:kellerkind/ui/training/training_hud.dart';
import 'package:kellerkind/workouts/workout.dart';
import 'package:material_ui/material_ui.dart';

const _enabled = bool.fromEnvironment('MOCKUPS');

Future<void> _loadFonts() async {
  final inter = FontLoader('Inter');
  for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
    inter.addFont(rootBundle.load('assets/fonts/Inter-$w.otf'));
  }
  await inter.load();
  final root = Platform.environment['FLUTTER_ROOT'];
  if (root != null) {
    final icons = File(
      '$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    );
    if (icons.existsSync()) {
      final l = FontLoader('MaterialIcons')
        ..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())));
      await l.load();
    }
  }
}

Future<void> _shoot(
  WidgetTester tester,
  String name,
  Widget child, {
  Size size = const Size(1920, 1080),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  final key = GlobalKey();
  await tester.pumpWidget(
    RepaintBoundary(
      key: key,
      child: MaterialApp(
        theme: kellerkindTheme(),
        debugShowCheckedModeBanner: false,
        home: child,
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final out = File('docs/design/mockups/$name.png');
    out.parent.createSync(recursive: true);
    out.writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

void main() {
  testWidgets('render mockups', skip: !_enabled, (tester) async {
    await tester.runAsync(_loadFonts);
    addTearDown(tester.view.reset);

    await _shoot(
      tester,
      'training-overlay',
      TrainingHud(data: sampleHudData, background: const VideoStandIn()),
    );
    await _shoot(
      tester,
      'training-overlay-ohne-hinweis',
      TrainingHud(
        data: TrainingHudData(
          workoutName: 'Schwelle 3×5',
          ftp: 250,
          segments: sampleSegments,
          elapsed: const Duration(minutes: 33, seconds: 10),
          intervalName: 'Sprint 1 von 2',
          intervalRemaining: const Duration(seconds: 12),
          targetPower: 325,
          nextIntervalName: 'Erholung',
          nextTargetPower: 125,
          power: 331,
          heartRate: 171,
          cadence: 108,
          paused: true,
          trace: sampleTrace(250, const Duration(minutes: 33, seconds: 10)),
        ),
        background: const VideoStandIn(),
        panelOpacity: 0.85,
      ),
    );
    await _shoot(
      tester,
      'training-overlay-1280',
      TrainingHud(data: sampleHudData, background: const VideoStandIn()),
      size: const Size(1280, 720),
    );
    // Tiles moved by the rider and scaled up (overlay mode).
    final moved = HudLayout()
      ..applyJson({
        'scale': 1.25,
        'opacity': 0.8,
        'tiles': {
          'power': [0.02, 0.35],
          'heartRate': [0.02, 0.52],
          'cue': [0.62, 0.12],
          'total': [0.4, 0.02],
        },
      });
    await _shoot(
      tester,
      'training-overlay-verschoben',
      TrainingHud(
        data: sampleHudData,
        background: const VideoStandIn(),
        layout: moved,
      ),
    );
    await _shoot(
      tester,
      'training-overlay-minimal',
      TrainingHud(
        data: sampleHudData,
        background: const VideoStandIn(),
        layout: HudLayout()..style = HudStyle.minimal,
      ),
    );
    await _shoot(
      tester,
      'training-overlay-klein',
      Scaffold(body: CompactHud(data: sampleHudData)),
      size: const Size(480, 270),
    );
    await _shoot(
      tester,
      'komponenten',
      const Scaffold(body: ComponentSheet()),
      size: const Size(1280, 980),
    );
  });

  testWidgets('render route mockups', skip: !_enabled, (tester) async {
    await tester.runAsync(_loadFonts);
    addTearDown(tester.view.reset);
    final route = sampleRoute();

    Widget ride(
      double at,
      HudStyle style, {
      RouteTheme theme = RouteTheme.clear,
      RouteCamera camera = RouteCamera.firstPerson,
    }) {
      final player =
          RoutePlayer(
              route: route,
              ftp: 250,
              trainer: DeviceManager(),
              readMetrics: () =>
                  (power: 238, cadence: 84, heartRate: 151, speed: null),
              physics: SpeedProfile.standard(),
            )
            ..distance = at
            ..elapsed = at / 6.4
            ..climbed = at * 0.021
            ..speedMs = 4.6;
      final data = routeHudData(
        player,
        power: 238,
        cadence: 84,
        heartRate: 151,
      );
      return TrainingHud(
        data: data,
        layout: HudLayout()..style = style,
        background: RouteScene(player: player, theme: theme, camera: camera),
        tiles: (style, opacity) => routeTiles(player, data, style, opacity),
      );
    }

    final climb = route.climbs.first;
    await _shoot(
      tester,
      'strecke-anstieg',
      ride(climb.startM + 40, HudStyle.tiles),
    );
    await _shoot(tester, 'strecke-minimal', ride(3000, HudStyle.minimal));
    await _shoot(
      tester,
      'strecke-abfahrt',
      ride(climb.endM + 400, HudStyle.tiles),
      size: const Size(1280, 720),
    );
    await _shoot(
      tester,
      'strecke-ziel',
      ride(route.lengthM - 45, HudStyle.minimal),
      size: const Size(1280, 720),
    );
    for (final theme in RouteTheme.values) {
      await _shoot(
        tester,
        'strecke-3rd-person-${theme.name}',
        ride(
          3000,
          HudStyle.tiles,
          theme: theme,
          camera: RouteCamera.thirdPerson,
        ),
        size: const Size(1280, 720),
      );
    }
    final app = AppState();
    for (final theme in RouteTheme.values.skip(1)) {
      app.settings.routeTheme.value = theme;
      await _shoot(
        tester,
        'strecke-start-${theme.name}',
        RouteRideScreen(app: app, route: route),
        size: const Size(1280, 720),
      );
    }
    await tester.pumpWidget(const SizedBox());
    app.settings.routeTheme.value = RouteTheme.clear;
    await _shoot(
      tester,
      'strecke-details',
      Scaffold(
        appBar: AppBar(title: Text(route.name)),
        body: RouteDetails(app: app, route: route),
      ),
      size: const Size(1280, 1000),
    );
  });

  testWidgets('render workout on a route', skip: !_enabled, (tester) async {
    await tester.runAsync(_loadFonts);
    addTearDown(tester.view.reset);
    final route = sampleRoute(), workout = _sampleWorkout();
    final player = WorkoutPlayer(
      workout: workout,
      ftp: 250,
      trainer: DeviceManager(),
      readMetrics: () => (power: 224, cadence: 88, heartRate: 152, speed: null),
      route: WorkoutRoute(route: route, physics: SpeedProfile.standard()),
    )..start();
    while (player.elapsed < 1210) {
      player.advance(const Duration(milliseconds: 250));
    }
    final data = hudDataOf(
      player,
      hudSegmentsOf(workout),
      power: 224,
      cadence: 88,
      heartRate: 152,
    );
    for (final style in HudStyle.values) {
      await _shoot(
        tester,
        'strecke-workout-${style.name}',
        TrainingHud(
          data: data,
          layout: HudLayout()..style = style,
          background: RouteScene(
            player: WorkoutRouteRide(player),
            camera: RouteCamera.thirdPerson,
          ),
          tiles: (style, opacity) => {
            HudTile.route: workoutRouteTile(player.route!, style, opacity),
          },
        ),
        size: const Size(1280, 720),
      );
    }
    await _shoot(
      tester,
      'strecke-workout-klein',
      Scaffold(
        body: CompactHud(data: data, note: workoutRouteNote(player.route!)),
      ),
      size: const Size(480, 270),
    );
    await tester.pumpWidget(const SizedBox());
    player.dispose();
    final app = AppState();
    await _shoot(
      tester,
      'strecke-workout-start',
      RideScreen(app: app, workout: workout, ftp: 250, route: route),
      size: const Size(1280, 720),
    );
    await tester.pumpWidget(const SizedBox());
    await _shoot(
      tester,
      'strecke-workout-details',
      Scaffold(
        appBar: AppBar(title: Text(route.name)),
        body: RouteDetails(app: app, route: route, workout: workout),
      ),
      size: const Size(1280, 800),
    );
  });
}

Workout _sampleWorkout() => parseWorkoutFile({
  'formatVersion': 1,
  'source': {'name': 'Test', 'url': '', 'license': ''},
  'workouts': [
    {
      'id': 'mockup',
      'name': 'Sweet Spot 3×10',
      'category': 'sweetspot',
      'segments': [
        {
          'durationSec': 600,
          'powerStart': 0.5,
          'powerEnd': 0.75,
          'kind': 'warmup',
        },
        for (var i = 0; i < 3; i++) ...[
          {
            'durationSec': 600,
            'powerStart': 0.9,
            'kind': 'work',
            'cadence': 88,
          },
          {'durationSec': 240, 'powerStart': 0.5, 'kind': 'recovery'},
        ],
        {
          'durationSec': 360,
          'powerStart': 0.6,
          'powerEnd': 0.4,
          'kind': 'cooldown',
        },
      ],
      'cues': <Object>[],
    },
  ],
}).single;

/// 42 km with two climbs, bends and small ups and downs.
RouteProfile sampleRoute() {
  final distance = <double>[], altitude = <double>[], track = <List<double>>[];
  var lat = 47.6, lng = 11.3, heading = 0.0, height = 640.0;
  for (var d = 0.0; d <= 42000; d += 10) {
    distance.add(d);
    altitude.add(height);
    track.add([lat, lng]);
    final km = d / 1000;
    final grade = switch (km) {
      > 6 && < 11 => 6.5 + 2.5 * math.sin(km * 5),
      > 12 && < 17 => -5.5 + 2 * math.sin(km * 4),
      > 24 && < 26.5 => 8.0 + 2 * math.sin(km * 6),
      > 28 && < 31 => -6.0,
      _ => 1.6 * math.sin(km * 2.3),
    };
    height += grade / 10;
    heading += 0.02 * math.sin(d / 90) * (1 + math.sin(d / 700));
    lat += 10 * math.cos(heading) / 111320;
    lng += 10 * math.sin(heading) / 75000;
  }
  return RouteProfile.fromStreams(
    id: 'a42',
    name: 'Kesselberg-Runde',
    distance: distance,
    altitude: altitude,
    track: track,
  );
}
