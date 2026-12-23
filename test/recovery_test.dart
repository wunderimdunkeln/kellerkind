import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kellerkind/app_state.dart';
import 'package:kellerkind/export/ride_recording.dart';
import 'package:kellerkind/export/speed_profile.dart';
import 'package:kellerkind/player/trainer_target.dart';
import 'package:kellerkind/player/workout_player.dart';
import 'package:kellerkind/recovery/close_guard.dart';
import 'package:kellerkind/recovery/ride_checkpoint.dart';
import 'package:kellerkind/recovery/ride_recovery_prompt.dart';
import 'package:kellerkind/routes/route_checkpoint.dart';
import 'package:kellerkind/routes/route_player.dart';
import 'package:kellerkind/routes/workout_route.dart';
import 'package:kellerkind/workouts/workout.dart';
import 'package:material_ui/material_ui.dart';

import 'routes/route_fixtures.dart';

class FakeTrainer implements TrainerTarget {
  @override
  bool trainerReady = true;
  @override
  Future<void> setTargetPower(int watts) async {}
  @override
  Future<void> setFreeRide() async {}
}

Workout _workout() => parseWorkoutFile({
  'formatVersion': 1,
  'source': {'name': 'Coach', 'url': 'u', 'license': 'l'},
  'workouts': [
    {
      'id': 'gen-1',
      'name': 'Sweet Spot 3×15',
      'category': 'sweetspot',
      'tss': 80,
      'segments': [
        {'durationSec': 120, 'powerStart': 0.5, 'powerEnd': 0.7},
        {'durationSec': 300, 'powerStart': 0.9, 'kind': 'work', 'cadence': 90},
        {'durationSec': 60, 'powerStart': null, 'kind': 'free'},
      ],
      'cues': [
        {'atSec': 120, 'text': 'Los geht’s', 'durationSec': 8},
      ],
    },
  ],
}).single;

/// Real file IO finishes outside fake time; alternate between both.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  late Directory tmp;
  late RideStore store;
  var now = DateTime(2026, 12, 19, 8, 0);
  DateTime clock() => now;
  metrics() => (power: 180, cadence: 88.0, heartRate: 140, speed: 30.0);

  WorkoutPlayer newPlayer() => WorkoutPlayer(
    workout: _workout(),
    ftp: 250,
    trainer: FakeTrainer(),
    readMetrics: metrics,
    recorder: RideRecorder(clock: clock),
  );

  void ride(WorkoutPlayer p, int seconds) {
    for (var i = 0; i < seconds; i++) {
      now = now.add(const Duration(seconds: 1));
      p.advance(const Duration(seconds: 1));
    }
  }

  setUp(() async {
    now = DateTime(2026, 12, 19, 8, 0);
    tmp = await Directory.systemTemp.createTemp('kk_rides');
    store = RideStore(Directory('${tmp.path}/rides'));
  });
  tearDown(() => tmp.delete(recursive: true));

  test('workout survives the JSON round trip', () {
    final w = _workout();
    final back = Workout.fromJson(
      jsonDecode(jsonEncode(workoutToJson(w))) as Map<String, dynamic>,
      w.source,
    );
    expect(back.id, w.id);
    expect(back.name, w.name);
    expect(back.category, w.category);
    expect(back.tss, 80);
    expect(back.durationSec, w.durationSec);
    expect(back.segments[1].cadence, 90);
    expect(back.segments[2].isFree, isTrue);
    expect(back.targetAt(60), w.targetAt(60));
    expect(back.cues.single.text, 'Los geht’s');
  });

  test('checkpoint every 30 s and at pause, restore continues', () async {
    final p = newPlayer();
    final cp = RideCheckpointer(p, store, clock: clock);
    p.start();
    ride(p, 20);
    await cp.idle;
    expect(await store.loadCheckpoint(), isNull);
    ride(p, 15);
    await cp.idle;
    var c = await store.loadCheckpoint();
    expect(c, isNotNull);
    expect(c!.riddenSec, 30);

    p.adjustIntensity(5);
    ride(p, 10);
    p.pause();
    await cp.idle;
    c = (await store.loadCheckpoint())!;
    expect(c.riddenSec, 45);
    expect(c.intensity, closeTo(1.05, 1e-9));
    expect(c.workout.name, 'Sweet Spot 3×15');
    // Crash: the old player is gone, nothing finished.
    cp.dispose();
    p.dispose();

    now = now.add(const Duration(minutes: 10));
    final q = c.toPlayer(
      trainer: FakeTrainer(),
      readMetrics: metrics,
      clock: clock,
    );
    expect(q.state, PlayerState.paused);
    expect(q.awaitingResume, isTrue);
    expect(q.elapsed, closeTo(45, 1e-9));
    expect(q.samples.length, 45);
    expect(q.intensity, closeTo(1.05, 1e-9));

    final cq = RideCheckpointer(q, store, clock: clock);
    q.start();
    expect(q.awaitingResume, isFalse);
    ride(q, 15);
    expect(q.samples.length, 60);
    expect(q.samples.last.t, 59);
    q.finish();
    await cq.idle;

    final rec = q.recording!;
    expect(rec.samples.length, 60);
    // The ten minutes away count as a pause, not as riding.
    expect(rec.timerTime, const Duration(seconds: 60));
    expect(await store.loadCheckpoint(), isNull);
    expect(cq.archived, isNotNull);
    expect(await cq.archived!.exists(), isTrue);
    expect(cq.archived!.path, endsWith('2026-12-19_0800_Sweet-Spot-3-15.fit'));
    cq.dispose();
    q.dispose();
  });

  test('a ride that never starts leaves an old checkpoint alone', () async {
    final p = newPlayer();
    final cp = RideCheckpointer(p, store, clock: clock);
    p.start();
    ride(p, 31);
    await cp.idle;
    cp.dispose();
    p.dispose();

    final other = newPlayer();
    final co = RideCheckpointer(other, store);
    other.finish();
    await co.idle;
    expect(await store.loadCheckpoint(), isNotNull);
    co.dispose();
    other.dispose();
  });

  test('broken checkpoint is set aside', () async {
    await store.dir.create(recursive: true);
    await File('${store.dir.path}/inprogress.json').writeAsString('{"for');
    expect(await store.loadCheckpoint(), isNull);
    expect(
      await File('${store.dir.path}/inprogress.broken.json').exists(),
      isTrue,
    );
  });

  test('restored player waits for pedalling to continue', () {
    final p = newPlayer();
    p.start();
    ride(p, 40);
    final c = RideCheckpoint.of(p, now: now);
    p.dispose();
    double? cadence = 0;
    final q = c.toPlayer(
      trainer: FakeTrainer(),
      readMetrics: () =>
          (power: 0, cadence: cadence, heartRate: null, speed: null),
    );
    q.advance(const Duration(seconds: 5));
    expect(q.state, PlayerState.paused);
    expect(q.elapsed, closeTo(40, 1e-9));
    cadence = 85;
    q.advance(const Duration(milliseconds: 500));
    expect(q.state, PlayerState.paused);
    q.advance(const Duration(milliseconds: 600));
    expect(q.state, PlayerState.running);
    expect(q.awaitingResume, isFalse);
    q.dispose();
  });

  test('a workout on a route goes on at the same place', () {
    final p = WorkoutPlayer(
      workout: _workout(),
      ftp: 250,
      trainer: FakeTrainer(),
      readMetrics: () =>
          (power: 200, cadence: 90, heartRate: null, speed: null),
      route: WorkoutRoute(route: hillRoute(), physics: SpeedProfile.standard()),
    )..start();
    for (var i = 0; i < 100; i++) {
      p.advance(const Duration(seconds: 1));
    }
    final json = jsonEncode(RideCheckpoint.of(p).toJson());
    final c = RideCheckpoint.fromJson(jsonDecode(json) as Map<String, dynamic>);
    final q = c.toPlayer(
      trainer: FakeTrainer(),
      readMetrics: () => (power: 0, cadence: 0, heartRate: null, speed: null),
    );
    expect(p.route!.ridden, greaterThan(500));
    expect(q.route!.ridden, p.route!.ridden);
    expect(q.route!.route.name, 'Hausrunde über den Berg');
    p.dispose();
    q.dispose();
  });

  testWidgets('start offers an interrupted ride and saves it', (tester) async {
    final guard = NoopCloseGuard();
    final app = AppState(dataDir: tmp, closeGuard: guard);
    await tester.runAsync(() async {
      final p = newPlayer();
      p.start();
      ride(p, 400);
      await app.rides!.saveCheckpoint(RideCheckpoint.of(p, now: now));
      p.dispose();
    });
    await tester.binding.setSurfaceSize(const Size(1400, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: RideRecoveryPrompt(app: app, child: const Text('Start')),
      ),
    );
    await settle(tester);
    expect(find.text('Unterbrochene Fahrt gefunden'), findsOneWidget);
    expect(find.textContaining('nach 6:40 Fahrzeit'), findsOneWidget);

    await tester.tap(find.text('Speichern und beenden'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Geschafft!'), findsOneWidget);
    await settle(tester);
    // Saved to the history (≥ 5 min) and as FIT; checkpoint gone.
    expect(app.history.value.rides.single.workoutId, 'gen-1');
    final left = await tester.runAsync(
      () => Directory('${tmp.path}/rides').list().map((e) => e.path).toList(),
    );
    expect(left!.where((f) => f.endsWith('.fit')), hasLength(1));
    expect(left.where((f) => f.endsWith('inprogress.json')), isEmpty);
    // Close guard: active on the ride screen, nothing to ask once finished.
    expect(await guard.onClose!(), isTrue);
  });

  testWidgets('an interrupted route ride is offered and continues', (
    tester,
  ) async {
    final app = (await tester.runAsync(() async {
      final a = AppState(dataDir: tmp);
      final player = RoutePlayer(
        route: hillRoute(),
        ftp: 250,
        trainer: a.devices,
        readMetrics: metrics,
        physics: SpeedProfile.standard(),
      )..start();
      for (var i = 0; i < 100; i++) {
        player.advance(const Duration(seconds: 1));
      }
      await a.rides!.saveRouteCheckpoint(RouteCheckpoint.of(player));
      player.dispose();
      return a;
    }))!;
    await tester.pumpWidget(
      MaterialApp(
        home: RideRecoveryPrompt(app: app, child: const SizedBox()),
      ),
    );
    await settle(tester);
    expect(find.textContaining('Hausrunde über den Berg'), findsOneWidget);
    await tester.tap(find.text('Weiterfahren'));
    await settle(tester);
    expect(find.textContaining('Unterbrochen bei'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await settle(tester);
  });
}
