import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../export/ride_recording.dart';
import '../workouts/workout.dart';
import 'trainer_target.dart';

enum PlayerState { ready, running, paused, finished }

/// One recorded second of a ride.
class PlayerSample {
  const PlayerSample({
    required this.t,
    this.target,
    this.power,
    this.cadence,
    this.heartRate,
  });
  final int t;
  final int? target;
  final int? power;
  final double? cadence;
  final int? heartRate;
}

/// Summary shown when the ride ends.
class RideSummary {
  const RideSummary({
    required this.durationSec,
    this.avgPower,
    this.normalizedPower,
    this.avgHeartRate,
    this.maxHeartRate,
    this.avgCadence,
    this.tss,
  });
  final int durationSec;
  final int? avgPower;
  final int? normalizedPower;
  final int? avgHeartRate;
  final int? maxHeartRate;
  final int? avgCadence;
  final int? tss;

  static RideSummary from(List<PlayerSample> samples, int ftp) {
    int? avg(Iterable<num?> xs) {
      final v = xs.whereType<num>().toList();
      if (v.isEmpty) return null;
      return (v.reduce((a, b) => a + b) / v.length).round();
    }

    final powers = samples.map((s) => s.power ?? 0).toList();
    int? np;
    if (samples.any((s) => s.power != null) && powers.length >= 30) {
      // Coggan: 30 s rolling average, 4th power mean, 4th root.
      var sum = 0.0;
      var window = 0.0;
      var n = 0;
      for (var i = 0; i < powers.length; i++) {
        window += powers[i];
        if (i >= 30) window -= powers[i - 30];
        if (i >= 29) {
          sum += math.pow(window / 30, 4);
          n++;
        }
      }
      np = math.pow(sum / n, 0.25).round();
    }
    final hrs = samples.map((s) => s.heartRate).whereType<int>();
    final duration = samples.length;
    int? tss;
    if (np != null && ftp > 0) {
      final intensity = np / ftp;
      tss = (duration * np * intensity / (ftp * 3600) * 100).round();
    }
    return RideSummary(
      durationSec: duration,
      avgPower: avg(samples.map((s) => s.power)),
      normalizedPower: np,
      avgHeartRate: avg(hrs),
      maxHeartRate: hrs.isEmpty ? null : hrs.reduce(math.max),
      avgCadence: avg(samples.map((s) => s.cadence)),
      tss: tss,
    );
  }
}

/// Plays a workout: keeps time, sends ERG targets to the trainer, exposes
/// the current cue and records one sample per second.
///
/// Time only moves while running. [advance] moves it by hand (tests); in
/// the app a timer calls it with real elapsed time.
class WorkoutPlayer extends ChangeNotifier {
  WorkoutPlayer({
    required this.workout,
    required this.ftp,
    required this.trainer,
    required this.readMetrics,
    RideRecorder? recorder,
  }) : recorder = recorder ?? RideRecorder();

  final Workout workout;
  final int ftp;
  final TrainerTarget trainer;

  /// Current sensor values, read once per recorded second.
  final ({int? power, double? cadence, int? heartRate, double? speed})
  Function()
  readMetrics;

  /// Full-resolution recording for FIT export and Strava.
  final RideRecorder recorder;

  /// Set once the ride has finished.
  RideRecording? recording;

  PlayerState state = PlayerState.ready;

  /// Seconds into the workout, including skipped time.
  double elapsed = 0;

  /// Intensity multiplier the rider can nudge (1.0 = as planned).
  double intensity = 1.0;

  final List<PlayerSample> samples = [];
  int _lastSampleSec = -1;
  int? _sentWatts;
  bool _sentFree = false;
  Timer? _timer;
  Stopwatch? _stopwatch;
  Duration _lastStopwatch = Duration.zero;

  // ---- Derived values for the UI ----

  ({int index, double offsetSec})? get _pos => workout.segmentAt(elapsed);

  WorkoutSegment? get currentSegment {
    final p = _pos;
    return p == null ? null : workout.segments[p.index];
  }

  WorkoutSegment? get nextSegment {
    final p = _pos;
    if (p == null || p.index + 1 >= workout.segments.length) return null;
    return workout.segments[p.index + 1];
  }

  /// Seconds left in the current interval.
  double get segmentRemaining {
    final p = _pos;
    if (p == null) return 0;
    return workout.segments[p.index].durationSec - p.offsetSec;
  }

  double get totalRemaining => math.max(0, workout.durationSec - elapsed);

  /// Target in watts right now, null in free ride or after the end.
  int? get targetWatts => _wattsAt(elapsed);

  int? _wattsAt(double t) {
    final p = workout.targetAt(t);
    return p == null ? null : (p * ftp * intensity).round();
  }

  int? get nextTargetWatts {
    final next = nextSegment;
    if (next == null || next.isFree) return null;
    return (next.powerStart! * ftp * intensity).round();
  }

  String? get cueText => workout.cueAt(elapsed)?.text;

  // ---- Controls ----

  void start() {
    if (state == PlayerState.running || state == PlayerState.finished) return;
    if (state == PlayerState.ready) {
      recorder.start();
    } else {
      recorder.resume();
    }
    state = PlayerState.running;
    _stopwatch = Stopwatch()..start();
    _lastStopwatch = Duration.zero;
    _timer = Timer.periodic(const Duration(milliseconds: 250), (_) {
      final now = _stopwatch!.elapsed;
      advance(now - _lastStopwatch);
      _lastStopwatch = now;
    });
    _syncTrainer(force: true);
    notifyListeners();
  }

  void pause() {
    if (state != PlayerState.running) return;
    _stopTimer();
    state = PlayerState.paused;
    recorder.pause();
    // Light, fixed load so stopping pedalling doesn't fight the trainer.
    trainer.setFreeRide();
    _sentFree = true;
    _sentWatts = null;
    notifyListeners();
  }

  void togglePause() => state == PlayerState.running ? pause() : start();

  /// Jumps to the start of the next interval.
  void skipSegment() {
    final p = _pos;
    if (p == null) return;
    elapsed += workout.segments[p.index].durationSec - p.offsetSec;
    // Skipped time is not ridden, so it is not recorded.
    _lastSampleSec = math.min(elapsed.floor(), workout.durationSec) - 1;
    _afterTimeChange();
  }

  /// Nudges intensity in 1 % steps, between 50 % and 150 %.
  void adjustIntensity(int percent) {
    intensity = ((intensity * 100 + percent).clamp(50, 150)) / 100;
    _syncTrainer(force: true);
    notifyListeners();
  }

  void finish() {
    if (state == PlayerState.finished) return;
    _stopTimer();
    final started = state != PlayerState.ready;
    state = PlayerState.finished;
    if (started) {
      recording = recorder.finish(name: workout.name, ftpWatts: ftp);
    }
    trainer.setFreeRide();
    notifyListeners();
  }

  RideSummary get summary => RideSummary.from(samples, ftp);

  /// Moves workout time forward by [dt] while running.
  @visibleForTesting
  void advance(Duration dt) {
    if (state != PlayerState.running) return;
    elapsed += dt.inMicroseconds / 1e6;
    _afterTimeChange();
  }

  void _afterTimeChange() {
    _record();
    if (elapsed >= workout.durationSec) {
      finish();
      return;
    }
    if (state == PlayerState.running) _syncTrainer();
    notifyListeners();
  }

  void _record() {
    final sec = math.min(elapsed.floor(), workout.durationSec);
    if (state != PlayerState.running) return;
    while (_lastSampleSec < sec - 1) {
      _lastSampleSec++;
      final m = readMetrics();
      recorder.addSample(
        powerWatts: m.power,
        cadenceRpm: m.cadence,
        speedKmh: m.speed,
        heartRateBpm: m.heartRate,
      );
      samples.add(
        PlayerSample(
          t: _lastSampleSec,
          target: _wattsAt(_lastSampleSec.toDouble()),
          power: m.power,
          cadence: m.cadence,
          heartRate: m.heartRate,
        ),
      );
    }
  }

  void _syncTrainer({bool force = false}) {
    if (!trainer.trainerReady) return;
    final w = targetWatts;
    if (w == null) {
      if (!_sentFree || force) {
        trainer.setFreeRide();
        _sentFree = true;
        _sentWatts = null;
      }
      return;
    }
    // Ramps change by fractions of a watt per tick; only send real changes.
    if (force || _sentWatts == null || (w - _sentWatts!).abs() >= 1) {
      trainer.setTargetPower(w);
      _sentWatts = w;
      _sentFree = false;
    }
  }

  void _stopTimer() {
    _timer?.cancel();
    _timer = null;
    _stopwatch?.stop();
  }

  @override
  void dispose() {
    _stopTimer();
    super.dispose();
  }
}
