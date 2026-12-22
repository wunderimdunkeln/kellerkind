import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kellerkind/export/fit_encoder.dart';
import 'package:kellerkind/export/ride_recording.dart';
import 'package:kellerkind/export/speed_profile.dart';
import 'package:kellerkind/player/trainer_target.dart';
import 'package:kellerkind/player/workout_player.dart' show PlayerState;
import 'package:kellerkind/recovery/ride_checkpoint.dart';
import 'package:kellerkind/routes/route_checkpoint.dart';
import 'package:kellerkind/routes/route_player.dart';
import 'package:kellerkind/ui/routes/route_ride_screen.dart';

import '../export/fit_test_helpers.dart';
import 'route_fixtures.dart';

class FakeTrainer implements GradeTarget {
  @override
  bool trainerReady = true;
  final List<double> grades = [];
  int free = 0;
  @override
  Future<void> setTargetPower(int watts) async => fail('no ERG on a route');
  @override
  Future<void> setFreeRide() async => free++;
  @override
  Future<void> setGrade(
    double percent, {
    required double crr,
    required double windKgM,
  }) async => grades.add(percent);
}

void main() {
  final physics = SpeedProfile.standard();
  late FakeTrainer trainer;
  late DateTime now;
  int? power;
  double? cadence;

  RoutePlayer create({double effect = 1}) => RoutePlayer(
    route: hillRoute(),
    ftp: 250,
    trainer: trainer,
    physics: physics,
    trainerEffect: effect,
    readMetrics: () =>
        (power: power, cadence: cadence, heartRate: 140, speed: 99),
    recorder: RideRecorder(clock: () => now),
  );

  void ride(RoutePlayer p, bool Function() until) {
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
    cadence = 90;
  });

  test('climbing is slow, descending fast and limited', () {
    final p = create()..start();
    ride(p, () => p.distance > 1500);
    final flat = p.speedMs;
    expect(flat * 3.6, closeTo(physics.steadyKmh(200), 1));
    ride(p, () => p.distance > 4000);
    final climb = p.speedMs;
    // 6 % at 200 W with 84 kg is about 12.5 km/h.
    expect(climb * 3.6, closeTo(12.5, 1));
    ride(p, () => p.distance > 6500);
    expect(p.speedMs, greaterThan(flat));
    expect(p.speedMs, lessThanOrEqualTo(RoutePlayer.maxSpeedMs));
    p.dispose();
  });

  test('without power the bike stops on the climb, never rolls back', () {
    final p = create()..start();
    ride(p, () => p.distance > 3000);
    power = 0;
    ride(p, () => p.speedMs == 0);
    final at = p.distance;
    for (var i = 0; i < 100; i++) {
      p.advance(const Duration(milliseconds: 250));
    }
    expect(p.distance, at);
    power = 200;
    ride(p, () => p.distance > at + 50);
    p.dispose();
  });

  test('trainer gets the grade, at most once a second', () {
    final p = create()..start();
    ride(p, () => p.distance > 4000);
    expect(trainer.grades.last, closeTo(6, 0.2));
    expect(trainer.grades.length, lessThan(p.elapsed));
    p.adjustTrainerEffect(-50);
    expect(trainer.grades.last, closeTo(3, 0.1));
    final speed = p.speedMs;
    ride(p, () => p.distance > 4200);
    expect(p.speedMs, closeTo(speed, 0.1), reason: 'speed keeps real grade');
    p.dispose();
  });

  test('rides to the end; recording has distance and altitude', () {
    final p = create()..start();
    ride(p, () => p.state == PlayerState.finished);
    expect(p.distance, p.route.lengthM);
    expect(p.climbed, closeTo(180, 4));
    expect(trainer.free, 1);
    final estimate = estimateRouteSeconds(p.route, physics, 200);
    expect(p.elapsed, closeTo(estimate, 15));

    final rec = p.recording!;
    expect(rec.distanceMeters, closeTo(10000, 15));
    final records = [
      for (final (type, v) in decodeFit(FitEncoder.encode(rec)))
        if (type == 20) v,
    ];
    final top = records
        .map((r) => r[2]! / 5 - 500)
        .reduce((a, b) => a > b ? a : b);
    expect(top, closeTo(580, 4));

    final done = completedRouteRide(p, rpe: 6)!;
    expect(done.workoutId, 'route:a1');
    expect(done.tss, greaterThan(10));
    expect(done.rpe, 6);
    p.dispose();
  });

  test('starts by pedalling', () {
    final p = create();
    power = 0;
    cadence = 0;
    p.advance(const Duration(seconds: 2));
    expect(p.state, PlayerState.ready);
    cadence = 60;
    p.advance(const Duration(milliseconds: 500));
    p.advance(const Duration(milliseconds: 500));
    expect(p.state, PlayerState.running);
    p.dispose();
  });

  test('losing the trainer pauses, pedalling after it is back resumes', () {
    final p = create()..start();
    ride(p, () => p.distance > 3000);
    trainer.trainerReady = false;
    p.advance(const Duration(milliseconds: 250));
    expect(p.state, PlayerState.paused);
    expect(p.connectionLost, isTrue);
    p.advance(const Duration(seconds: 5));
    expect(p.state, PlayerState.paused);
    trainer.trainerReady = true;
    final sent = trainer.grades.length;
    p.advance(const Duration(milliseconds: 600));
    p.advance(const Duration(milliseconds: 600));
    expect(p.state, PlayerState.running);
    expect(trainer.grades.length, sent + 1, reason: 'grade is sent again');
    p.dispose();
  });

  test('checkpoint: a crashed ride goes on where it stopped', () async {
    final tmp = await Directory.systemTemp.createTemp('kk_route_cp');
    addTearDown(() => tmp.delete(recursive: true));
    final store = RideStore(tmp);
    final p = create();
    final cp = RouteCheckpointer(p, store);
    p.start();
    ride(p, () => p.elapsed > 95);
    await cp.idle;
    final c = (await store.loadRouteCheckpoint())!;
    expect(await store.loadCheckpoint(), isNull, reason: 'no workout');
    expect(c.elapsed, closeTo(90, 1));
    expect(c.distance, greaterThan(500));
    jsonEncode(c.toJson());

    final back = c.toPlayer(
      trainer: trainer,
      physics: physics,
      readMetrics: () =>
          (power: power, cadence: cadence, heartRate: null, speed: null),
    );
    expect(back.state, PlayerState.paused);
    expect(back.awaitingResume, isTrue);
    back.start();
    back.advance(const Duration(seconds: 1));
    expect(back.distance, greaterThan(c.distance));
    expect(back.samples.length, c.samples.length + 1);
    back.dispose();

    p.finish();
    await cp.idle;
    expect(await store.loadRouteCheckpoint(), isNull);
    expect(tmp.listSync().single.path, endsWith('.fit'));
    cp.dispose();
    p.dispose();
  });
}
