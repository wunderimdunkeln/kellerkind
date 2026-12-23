import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../export/ride_recording.dart' hide RideSummary;
import '../export/speed_profile.dart';
import '../player/trainer_target.dart';
import '../player/workout_player.dart';
import 'route_profile.dart';
import 'route_ride.dart';

/// Rides a [RouteProfile]: the rider's power moves the bike along the
/// route, and the trainer gets the grade of the current position.
///
/// The counterpart of [WorkoutPlayer] for routes. Starting by pedalling and
/// pausing on a lost connection work the same way, but there is no target
/// power: how fast it goes is up to the rider.
class RoutePlayer extends ChangeNotifier implements RouteRide {
  RoutePlayer({
    required this.route,
    required this.ftp,
    required this.trainer,
    required this.readMetrics,
    required this.physics,
    double trainerEffect = 1,
    RideRecorder? recorder,
  }) : recorder = recorder ?? RideRecorder(),
       _effect = trainerEffect.clamp(0.0, 1.0);

  static const _tick = Duration(milliseconds: 250);

  /// Going downhill the rider brakes at this speed, as there are no bends
  /// to slow down for.
  static const maxSpeedMs = 65 / 3.6;

  /// Smallest grade change in percent worth telling the trainer, and the
  /// shortest time between two changes.
  static const gradeStep = 0.1;
  static const gradeInterval = Duration(seconds: 1);

  @override
  final RouteProfile route;
  @override
  final int ftp;
  final GradeTarget trainer;
  @override
  final ({int? power, double? cadence, int? heartRate, double? speed})
  Function()
  readMetrics;

  /// Weight and air drag of the rider, for the speed.
  final SpeedProfile physics;
  final RideRecorder recorder;

  /// Set once the ride has finished.
  RideRecording? recording;

  @override
  PlayerState state = PlayerState.ready;

  /// Ridden time in seconds.
  double elapsed = 0;

  /// Position on the route in metres.
  @override
  double distance = 0;
  @override
  double speedMs = 0;

  /// Metres climbed so far.
  double climbed = 0;

  final List<PlayerSample> samples = [];

  /// The ride waits, paused, where it was interrupted (crash recovery).
  bool awaitingResume = false;

  /// Paused because the trainer's connection dropped.
  bool connectionLost = false;
  bool _trainerSeen = false;
  bool _wasReady = false;

  double _effect;
  double? _sentGrade;
  Duration _sinceGrade = Duration.zero;
  Duration _pedalFor = Duration.zero;
  Timer? _timer;
  final Stopwatch _stopwatch = Stopwatch();

  // ---- Values for the UI ----

  double get grade => route.gradeAt(distance);
  double get altitude => route.elevationAt(distance);
  double get remaining => math.max(0, route.lengthM - distance);
  double get progress => (distance / route.lengthM).clamp(0.0, 1.0);

  /// How much of the grade the trainer simulates, 0..1. The speed always
  /// follows the real grade: with less effect a climb takes as long as
  /// before, but the legs need smaller gear changes.
  double get trainerEffect => _effect;

  void adjustTrainerEffect(int percent) {
    _effect = ((_effect * 100).round() + percent).clamp(0, 100) / 100;
    if (state == PlayerState.running) _sendGrade(force: true);
    notifyListeners();
  }

  bool get trainerBack => connectionLost && trainer.trainerReady;

  RideSummary get summary => RideSummary.from(samples, ftp);

  // ---- Controls ----

  /// Waits for the rider to pedal off. Call once the screen is shown.
  void armAutoStart() {
    if (state == PlayerState.ready || awaitingResume) _startTimer();
  }

  void start() {
    if (state == PlayerState.running || state == PlayerState.finished) return;
    state == PlayerState.ready ? recorder.start() : recorder.resume();
    connectionLost = false;
    awaitingResume = false;
    _trainerSeen = trainer.trainerReady;
    state = PlayerState.running;
    _pedalFor = Duration.zero;
    _startTimer();
    _sendGrade(force: true);
    notifyListeners();
  }

  void pause() {
    if (state != PlayerState.running) return;
    _stopTimer();
    state = PlayerState.paused;
    speedMs = 0;
    recorder.pause();
    trainer.setFreeRide();
    _sentGrade = null;
    notifyListeners();
  }

  void togglePause() => state == PlayerState.running ? pause() : start();

  void finish() {
    if (state == PlayerState.finished) return;
    _stopTimer();
    awaitingResume = false;
    final started = state != PlayerState.ready;
    state = PlayerState.finished;
    speedMs = 0;
    if (started) {
      recording = recorder.finish(name: route.name, ftpWatts: ftp);
    }
    trainer.setFreeRide();
    notifyListeners();
  }

  /// Puts an interrupted ride back, paused at [distance]. Pass its
  /// recording as `recorder` to the constructor; [start] continues.
  void restore({
    required double distance,
    required double elapsed,
    required double climbed,
    required List<PlayerSample> samples,
  }) {
    if (state != PlayerState.ready) return;
    this.distance = distance;
    this.elapsed = elapsed;
    this.climbed = climbed;
    this.samples.addAll(samples);
    state = PlayerState.paused;
    awaitingResume = true;
    notifyListeners();
  }

  // ---- Time ----

  void _startTimer() {
    _stopTimer();
    _stopwatch
      ..reset()
      ..start();
    var last = Duration.zero;
    _timer = Timer.periodic(_tick, (_) {
      final now = _stopwatch.elapsed;
      final dt = now - last;
      last = now;
      advance(dt);
    });
  }

  void _stopTimer() {
    _timer?.cancel();
    _timer = null;
    _stopwatch.stop();
  }

  /// Moves the ride forward by [dt]; the timer calls it, and tests do.
  @visibleForTesting
  void advance(Duration dt) {
    switch (state) {
      case PlayerState.finished:
        return;
      case PlayerState.ready || PlayerState.paused:
        if (state == PlayerState.ready || awaitingResume || connectionLost) {
          _watchForStart(dt);
        }
        return;
      case PlayerState.running:
    }
    if (trainer.trainerReady) {
      _trainerSeen = true;
    } else if (_trainerSeen) {
      pause();
      connectionLost = true;
      _pedalFor = Duration.zero;
      _startTimer();
      notifyListeners();
      return;
    }
    final seconds = dt.inMicroseconds / 1e6;
    final before = speedMs;
    speedMs = math.min(
      physics.step(
        before,
        readMetrics().power ?? 0,
        seconds,
        gradePercent: grade,
      ),
      maxSpeedMs,
    );
    final from = altitude;
    distance = math.min(
      distance + (before + speedMs) / 2 * seconds,
      route.lengthM,
    );
    climbed += math.max(0, altitude - from);
    elapsed += seconds;
    _record();
    if (distance >= route.lengthM) {
      finish();
      return;
    }
    _sinceGrade += dt;
    _sendGrade();
    notifyListeners();
  }

  void _watchForStart(Duration dt) {
    if (connectionLost) {
      if (!trainer.trainerReady) {
        _wasReady = false;
        _pedalFor = Duration.zero;
        return;
      }
      if (!_wasReady) {
        _wasReady = true;
        // It may come back holding the last climb.
        trainer.setFreeRide();
        notifyListeners();
      }
    }
    final m = readMetrics();
    final cadence = state == PlayerState.ready
        ? WorkoutPlayer.startCadence
        : WorkoutPlayer.resumeCadence;
    if ((m.cadence ?? 0) >= cadence ||
        (m.power ?? 0) >= WorkoutPlayer.startWatts) {
      _pedalFor += dt;
      if (_pedalFor >= WorkoutPlayer.startHold) start();
    } else {
      _pedalFor = Duration.zero;
    }
  }

  void _record() {
    while (samples.length < elapsed.floor()) {
      final m = readMetrics();
      recorder.addSample(
        powerWatts: m.power,
        cadenceRpm: m.cadence,
        speedKmh: speedMs * 3.6,
        heartRateBpm: m.heartRate,
        distanceMeters: distance,
        altitudeMeters: altitude,
      );
      samples.add(
        PlayerSample(
          t: samples.length,
          power: m.power,
          cadence: m.cadence,
          heartRate: m.heartRate,
        ),
      );
    }
  }

  void _sendGrade({bool force = false}) {
    final ready = trainer.trainerReady;
    // A trainer that just came back forgot its grade.
    if (ready && !_wasReady) force = true;
    _wasReady = ready;
    if (!ready) return;
    final g = grade * _effect;
    final sent = _sentGrade;
    if (!force &&
        sent != null &&
        ((g - sent).abs() < gradeStep || _sinceGrade < gradeInterval)) {
      return;
    }
    _sinceGrade = Duration.zero;
    _sentGrade = g;
    trainer.setGrade(g, crr: physics.crr, windKgM: physics.windKgM);
  }

  @override
  void dispose() {
    _stopTimer();
    super.dispose();
  }
}

/// How long the route takes at a steady [watts], in seconds. Starts and
/// ends like a real ride would; stops are not included.
double estimateRouteSeconds(
  RouteProfile route,
  SpeedProfile physics,
  int watts,
) {
  var v = 0.0, d = 0.0, t = 0.0;
  const limit = 24 * 3600;
  while (d < route.lengthM && t < limit) {
    final next = math.min(
      physics.step(v, watts, 1, gradePercent: route.gradeAt(d)),
      RoutePlayer.maxSpeedMs,
    );
    d += (v + next) / 2;
    v = next;
    t++;
  }
  return t;
}
