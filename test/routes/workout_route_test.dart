import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kellerkind/app_state.dart';
import 'package:kellerkind/export/ride_recording.dart';
import 'package:kellerkind/export/speed_profile.dart';
import 'package:kellerkind/player/trainer_target.dart';
import 'package:kellerkind/player/workout_player.dart';
import 'package:kellerkind/routes/route_player.dart';
import 'package:kellerkind/routes/workout_route.dart';
import 'package:kellerkind/ui/ride_screen.dart';
import 'package:kellerkind/ui/routes/route_elevation.dart';
import 'package:kellerkind/ui/routes/route_ride_screen.dart';
import 'package:kellerkind/ui/routes/route_scene.dart';
import 'package:kellerkind/ui/routes/routes_screen.dart';
import 'package:kellerkind/ui/training/compact_hud.dart';
import 'package:kellerkind/ui/training/hud_layout.dart';
import 'package:kellerkind/ui/workout_detail_screen.dart';
import 'package:kellerkind/workouts/workout.dart';
import 'package:material_ui/material_ui.dart';

import '../overlay_test.dart' show FakeWindow;
import 'route_fixtures.dart';

/// Any grade would throw the trainer out of ERG mode.
class FakeTrainer implements GradeTarget {
  @override
  bool trainerReady = true;
  final List<int> watts = [];
  @override
  Future<void> setTargetPower(int w) async => watts.add(w);
  @override
  Future<void> setFreeRide() async {}
  @override
  Future<void> setGrade(
    double percent, {
    required double crr,
    required double windKgM,
  }) async => fail('no grade during a workout');
}

/// 10 min easy, 20 min at 90 %, 60 min at 80 %.
Workout workout() => parseWorkoutFile({
  'formatVersion': 1,
  'source': {'name': 'Test', 'url': 'u', 'license': 'l'},
  'workouts': [
    {
      'id': 'w1',
      'name': 'Schwelle',
      'category': 'sweetspot',
      'segments': [
        {'durationSec': 600, 'powerStart': 0.5, 'kind': 'warmup'},
        {'durationSec': 1200, 'powerStart': 0.9, 'kind': 'work'},
        {'durationSec': 3600, 'powerStart': 0.8, 'kind': 'work'},
      ],
      'cues': <Object>[],
    },
  ],
}).single;

void main() {
  final physics = SpeedProfile.standard();
  late FakeTrainer trainer;
  late DateTime now;
  int? power;

  WorkoutPlayer create() => WorkoutPlayer(
    workout: workout(),
    ftp: 250,
    trainer: trainer,
    readMetrics: () => (power: power, cadence: 90, heartRate: 140, speed: 99),
    recorder: RideRecorder(clock: () => now),
    route: WorkoutRoute(route: hillRoute(), physics: physics),
  );

  void ride(WorkoutPlayer p, bool Function() until) {
    for (var i = 0; i < 40000 && !until(); i++) {
      now = now.add(const Duration(milliseconds: 250));
      p.advance(const Duration(milliseconds: 250));
    }
    expect(until(), isTrue);
  }

  setUp(() {
    trainer = FakeTrainer();
    now = DateTime.utc(2026, 12, 22, 18);
    power = 200;
  });

  test('the workout sets the watts, the route only the speed', () {
    final p = create()..start();
    final r = p.route!;
    ride(p, () => r.ridden > 1500);
    expect(r.speedMs * 3.6, closeTo(physics.steadyKmh(200), 1));
    ride(p, () => r.ridden > 4000);
    expect(r.grade, closeTo(6, 0.5));
    expect(r.speedMs * 3.6, closeTo(12.5, 1));
    expect(p.commandedWatts, p.targetWatts);
    expect(trainer.watts.last, 225);
    p.dispose();
  });

  test('no movement while paused or for skipped intervals', () {
    final p = create()..start();
    final r = p.route!;
    ride(p, () => r.ridden > 500);
    p.pause();
    expect(r.speedMs, 0);
    final at = r.ridden;
    p.advance(const Duration(seconds: 10));
    p.start();
    p.skipSegment();
    expect(p.elapsed, 600);
    expect(r.ridden, at);
    p.dispose();
  });

  test('a short route starts over, and the recording has no jumps', () {
    final p = create()..start();
    final r = p.route!;
    ride(p, () => p.state == PlayerState.finished);
    expect(r.laps, greaterThanOrEqualTo(1));
    expect(r.position, lessThan(r.route.lengthM));
    final samples = p.recording!.samples;
    // The route ends 80 m higher than it starts.
    expect(r.climbed, greaterThan(180.0 * r.laps - 5));
    for (var i = 1; i < samples.length; i++) {
      final a = samples[i - 1], b = samples[i];
      final step = b.distanceMeters - a.distanceMeters;
      expect(step, inInclusiveRange(0, RoutePlayer.maxSpeedMs + 0.01));
      expect((b.altitudeMeters! - a.altitudeMeters!).abs(), lessThan(2));
    }
    expect(samples.last.distanceMeters, closeTo(r.ridden, 20));
    p.dispose();
  });

  test('the estimate fits a ride at the planned watts', () {
    late final WorkoutPlayer p;
    p = WorkoutPlayer(
      workout: workout(),
      ftp: 250,
      trainer: trainer,
      readMetrics: () =>
          (power: p.targetWatts ?? 0, cadence: 90, heartRate: 1, speed: 1),
      recorder: RideRecorder(clock: () => now),
      route: WorkoutRoute(route: hillRoute(), physics: physics),
    )..start();
    ride(p, () => p.state == PlayerState.finished);
    final guess = estimateWorkoutDistance(workout(), hillRoute(), physics, 250);
    expect(guess, closeTo(p.route!.ridden, p.route!.ridden * 0.01));
    p.dispose();
  });

  Future<void> pump(WidgetTester tester, Widget home, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: home));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('the workout page leads to the routes', (tester) async {
    final app = AppState(overlayWindow: FakeWindow());
    await pump(
      tester,
      WorkoutDetailScreen(app: app, workout: workout()),
      const Size(1280, 900),
    );
    await tester.tap(find.text('Auf einer Strecke fahren'));
    await tester.pumpAndSettle();
    expect(find.text('Strecke für „Schwelle“'), findsOneWidget);
  });

  testWidgets('from the route into the workout', (tester) async {
    final app = AppState(overlayWindow: FakeWindow());
    await pump(
      tester,
      Scaffold(
        body: RouteDetails(app: app, route: hillRoute(), workout: workout()),
      ),
      const Size(1280, 900),
    );
    expect(find.textContaining('beginnt sie von vorn'), findsOneWidget);
    await tester.tap(find.text('Workout hier fahren'));
    await tester.pumpAndSettle();
    expect(find.byType(RideScreen), findsOneWidget);
    expect(find.byType(RouteRideScreen), findsNothing);
    expect(find.byType(RouteScene), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('ride screen in every view and overlay', (tester) async {
    final app = AppState(overlayWindow: FakeWindow());
    await pump(
      tester,
      RideScreen(app: app, workout: workout(), ftp: 250, route: hillRoute()),
      const Size(800, 600),
    );
    expect(tester.takeException(), isNull);
    expect(tester.getRect(find.text('Start')).bottom, lessThan(600));
    await tester.tap(find.text('Start'));
    app.devices.handleBikeData(power: 125, cadence: 90, speed: 30);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(RouteElevation), findsOneWidget);
    expect(find.text('125'), findsWidgets);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
    await tester.pump();
    expect(
      tester.widget<RouteScene>(find.byType(RouteScene)).camera,
      RouteCamera.thirdPerson,
    );

    app.settings.hud.style = HudStyle.minimal;
    await tester.pump();
    expect(find.byType(RouteElevation), findsNothing);
    expect(find.text('km/h'), findsOneWidget);

    await app.overlay.enter();
    await tester.pump();
    expect(find.byType(RouteScene), findsNothing, reason: 'video behind');
    expect(find.text('km/h'), findsOneWidget);

    await app.overlay.enterCompact();
    tester.view.physicalSize = const Size(480, 270);
    await tester.pump();
    expect(find.byType(CompactHud), findsOneWidget);
    expect(find.textContaining('km/h'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('without a route everything is as before', (tester) async {
    final app = AppState(overlayWindow: FakeWindow());
    await pump(
      tester,
      RideScreen(app: app, workout: workout(), ftp: 250),
      const Size(1280, 720),
    );
    expect(find.byType(RouteScene), findsNothing);
    expect(find.text('KAMERA'), findsNothing);
    expect(app.settings.hud.rects.keys, isNot(contains(HudTile.route)));
    await tester.pumpWidget(const SizedBox());
  });
}
