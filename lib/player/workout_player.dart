import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../export/ride_recording.dart';
import '../routes/workout_route.dart';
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
    this.autoStart = true,
    this.route,
    RideRecorder? recorder,
  }) : recorder = recorder ?? RideRecorder();

  // ---- Tuning ----

  /// Pedalling this fast (or producing [startWatts]) starts the workout.
  static const double startCadence = 30;
  static const int startWatts = 40;

  /// How long pedalling must last before it counts, so a single crank
  /// nudge while clipping in does not start the ride.
  static const Duration startHold = Duration(seconds: 1);

  /// Time to move between two ERG targets at an interval change. Short
  /// enough that intervals still feel crisp, long enough that the legs
  /// are not hit by a wall.
  static const double transitionSec = 3;

  /// Slowest ramp rate in W/s. Workout ramps slower than this are
  /// followed exactly; small changes settle within a tick or two.
  static const double minRampRate = 25;

  /// Below this cadence for [stopHold] the rider counts as stopped.
  static const double stopCadence = 15;
  static const Duration stopHold = Duration(seconds: 2);

  /// Cadence that counts as pedalling again after a stop.
  static const double resumeCadence = 40;
  static const Duration resumeHold = Duration(seconds: 1);

  /// Time to climb from the restart load back to the target.
  static const double restartRampSec = 8;

  /// Pedalling this long after the trainer is back resumes a workout
  /// that was paused by a lost connection.
  static const Duration reconnectResumeHold = Duration(seconds: 1);

  /// Starts the workout by itself once the rider pedals (see
  /// [startCadence]). The start button keeps working either way.
  final bool autoStart;

  final Workout workout;
  final int ftp;
  final TrainerTarget trainer;

  /// The route this workout is ridden on, or null. It moves along with the
  /// ridden time; skipped intervals and pauses do not count.
  final WorkoutRoute? route;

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

  /// ERG value actually commanded, moving smoothly towards [targetWatts].
  double? _erg;

  /// W/s of the transition in progress, null when settled.
  double? _ergRate;

  /// True while the rider has stopped pedalling mid-workout; the trainer
  /// then holds [restartWatts] so pulling away is easy.
  bool stopped = false;

  /// True after [restore] until the rider starts again: the ride waits,
  /// paused, at the point where it was interrupted.
  bool awaitingResume = false;

  /// True while the workout is paused because the trainer's connection
  /// dropped. Pedalling (or the start button) resumes once it is back.
  bool connectionLost = false;

  /// The trainer was connected at some point of this ride, so losing it
  /// pauses the workout. Rides without a trainer are not paused.
  bool _trainerSeen = false;

  /// Trainer readiness at the last sync, to resend the target once a
  /// dropped trainer is back.
  bool _wasReady = false;

  /// Free ride sent to the trainer after it came back during a pause.
  bool _releasedAfterReconnect = false;

  Duration _pedalFor = Duration.zero;
  Duration _idleFor = Duration.zero;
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

  /// The ERG value the trainer is asked for right now; differs from
  /// [targetWatts] while a transition or restart ramp runs.
  int? get commandedWatts => _erg?.round();

  /// Light load held while the rider is stopped: easy to pull away
  /// against, never above the planned target.
  int get restartWatts {
    final low = math.max(40, (ftp * 0.3).round());
    final t = targetWatts;
    return t == null ? low : math.min(low, t);
  }

  // ---- Controls ----

  void start() {
    if (state == PlayerState.running || state == PlayerState.finished) return;
    final resuming = state == PlayerState.paused;
    if (state == PlayerState.ready) {
      recorder.start();
    } else {
      recorder.resume();
    }
    _stopTimer();
    connectionLost = false;
    // Started by hand while the trainer is still missing: ride on without
    // it, it is picked up again as soon as it is back.
    _trainerSeen = trainer.trainerReady;
    state = PlayerState.running;
    awaitingResume = false;
    _stopwatch = Stopwatch()..start();
    _lastStopwatch = Duration.zero;
    _timer = Timer.periodic(const Duration(milliseconds: 250), (_) {
      final now = _stopwatch!.elapsed;
      advance(now - _lastStopwatch);
      _lastStopwatch = now;
    });
    _pedalFor = Duration.zero;
    _idleFor = Duration.zero;
    stopped = false;
    if (resuming && targetWatts != null) {
      // After a pause the legs start from a light load and climb back
      // like after a stop, instead of hitting the full target at once.
      _erg = restartWatts.toDouble();
      _syncTrainer(force: true);
      final t = targetWatts!;
      if (t > _erg!) _ergRate = math.max((t - _erg!) / restartRampSec, 1);
    } else {
      _syncTrainer(force: true, snap: true);
    }
    notifyListeners();
  }

  /// Starts the ride timer for [autoStart] while waiting in [PlayerState.ready].
  /// Call once the ride screen is shown.
  /// After [restore] it waits the same way to continue the ride.
  void armAutoStart() {
    final waiting = state == PlayerState.ready || awaitingResume;
    if (!autoStart || !waiting || _timer != null) return;
    _stopwatch = Stopwatch()..start();
    _lastStopwatch = Duration.zero;
    _timer = Timer.periodic(const Duration(milliseconds: 250), (_) {
      final now = _stopwatch!.elapsed;
      final dt = now - _lastStopwatch;
      _lastStopwatch = now;
      if (state == PlayerState.ready || awaitingResume) advance(dt);
    });
  }

  /// Puts an interrupted ride back (crash recovery): paused at [elapsed]
  /// with the samples recorded so far. Pass the restored recording as
  /// `recorder` to the constructor. [start] continues it.
  void restore({
    required double elapsed,
    required double intensity,
    required List<PlayerSample> samples,
  }) {
    if (state != PlayerState.ready) return;
    this.elapsed = elapsed;
    this.intensity = intensity;
    this.samples
      ..clear()
      ..addAll(samples);
    _lastSampleSec = math.min(elapsed.floor(), workout.durationSec) - 1;
    state = PlayerState.paused;
    awaitingResume = true;
    notifyListeners();
  }

  void pause() {
    if (state != PlayerState.running) return;
    _stopTimer();
    state = PlayerState.paused;
    recorder.pause();
    route?.speedMs = 0;
    // Light, fixed load so stopping pedalling doesn't fight the trainer.
    trainer.setFreeRide();
    _sentFree = true;
    _sentWatts = null;
    _erg = null;
    _ergRate = null;
    stopped = false;
    connectionLost = false;
    notifyListeners();
  }

  /// Pauses because the trainer is gone, and keeps watching so the ride
  /// resumes by pedalling once the trainer is connected again.
  void _pauseForConnection() {
    pause();
    connectionLost = true;
    _releasedAfterReconnect = false;
    _pedalFor = Duration.zero;
    _stopwatch = Stopwatch()..start();
    _lastStopwatch = Duration.zero;
    _timer = Timer.periodic(const Duration(milliseconds: 250), (_) {
      final now = _stopwatch!.elapsed;
      final dt = now - _lastStopwatch;
      _lastStopwatch = now;
      advance(dt);
    });
    notifyListeners();
  }

  /// Waiting for the trainer: once it is back, release it to free ride
  /// (it may come back in whatever mode it had) and resume on pedalling.
  void _watchForReconnect(Duration dt) {
    if (!trainer.trainerReady) {
      _pedalFor = Duration.zero;
      if (_releasedAfterReconnect) {
        _releasedAfterReconnect = false;
        notifyListeners();
      }
      return;
    }
    if (!_releasedAfterReconnect) {
      _releasedAfterReconnect = true;
      trainer.setFreeRide();
      _sentFree = true;
      _sentWatts = null;
      notifyListeners();
    }
    if (_pedalling(resumeCadence, startWatts) == true) {
      _pedalFor += dt;
      if (_pedalFor >= reconnectResumeHold) start();
    } else {
      _pedalFor = Duration.zero;
    }
  }

  /// The trainer is connected again after [connectionLost].
  bool get trainerBack => connectionLost && trainer.trainerReady;

  void togglePause() => state == PlayerState.running ? pause() : start();

  /// Jumps to the start of the next interval.
  void skipSegment() {
    final p = _pos;
    if (p == null) return;
    skipToSegment(p.index + 1);
  }

  /// Jumps forward to the start of segment [index] (e.g. the cool-down
  /// after an aborted ramp test). Does nothing for earlier segments.
  void skipToSegment(int index) {
    final p = _pos;
    if (p == null || index <= p.index) return;
    var start = 0;
    for (var i = 0; i < index && i < workout.segments.length; i++) {
      start += workout.segments[i].durationSec;
    }
    elapsed = start.toDouble();
    // Skipped time is not ridden, so it is not recorded.
    _lastSampleSec = math.min(elapsed.floor(), workout.durationSec) - 1;
    _afterTimeChange();
  }

  /// Nudges intensity in 1 % steps, between 50 % and 150 %.
  void adjustIntensity(int percent) {
    intensity = ((intensity * 100 + percent).clamp(50, 150)) / 100;
    _syncTrainer(force: true, snap: !stopped);
    notifyListeners();
  }

  void finish() {
    if (state == PlayerState.finished) return;
    _stopTimer();
    awaitingResume = false;
    final started = state != PlayerState.ready;
    state = PlayerState.finished;
    route?.speedMs = 0;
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
    if (state == PlayerState.ready || awaitingResume) {
      _watchForStart(dt);
      return;
    }
    if (state == PlayerState.paused && connectionLost) {
      _watchForReconnect(dt);
      return;
    }
    if (state != PlayerState.running) return;
    if (trainer.trainerReady) {
      _trainerSeen = true;
    } else if (_trainerSeen) {
      _pauseForConnection();
      return;
    }
    final seconds = dt.inMicroseconds / 1e6;
    elapsed += seconds;
    route?.advance(seconds, readMetrics().power ?? 0);
    _watchForStop(dt);
    _afterTimeChange(dt);
  }

  void _afterTimeChange([Duration dt = Duration.zero]) {
    _record();
    if (elapsed >= workout.durationSec) {
      finish();
      return;
    }
    if (state == PlayerState.running) _syncTrainer(dt: dt);
    notifyListeners();
  }

  /// Is the rider pedalling? Uses cadence, or power when no cadence
  /// source exists. Null when there is nothing to go by.
  bool? _pedalling(double cadenceLimit, int wattsLimit) {
    final m = readMetrics();
    if (m.cadence != null) {
      return m.cadence! >= cadenceLimit ||
          (m.power != null && m.power! >= wattsLimit);
    }
    if (m.power != null) return m.power! >= wattsLimit;
    return null;
  }

  void _watchForStart(Duration dt) {
    if (!autoStart) return;
    if (_pedalling(startCadence, startWatts) == true) {
      _pedalFor += dt;
      if (_pedalFor >= startHold) start();
    } else {
      _pedalFor = Duration.zero;
    }
  }

  void _watchForStop(Duration dt) {
    if (!stopped) {
      final pedalling = _pedalling(stopCadence, 10);
      if (pedalling == false) {
        _idleFor += dt;
        if (_idleFor >= stopHold) {
          stopped = true;
          _pedalFor = Duration.zero;
        }
      } else {
        _idleFor = Duration.zero;
      }
      return;
    }
    if (_pedalling(resumeCadence, startWatts) == true) {
      _pedalFor += dt;
      if (_pedalFor >= resumeHold) {
        stopped = false;
        _idleFor = Duration.zero;
        // Climb back over a longer ramp than a normal interval change.
        final t = targetWatts;
        if (t != null && _erg != null && t > _erg!) {
          _ergRate = math.max((t - _erg!) / restartRampSec, 1);
        }
      }
    } else {
      _pedalFor = Duration.zero;
    }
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
        speedKmh: route == null ? m.speed : route!.speedMs * 3.6,
        heartRateBpm: m.heartRate,
        distanceMeters: route?.ridden,
        altitudeMeters: route?.altitude,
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

  /// Moves the commanded ERG value towards the goal: the target, or the
  /// restart load while stopped. Jumps between intervals become a short
  /// linear ramp; workout ramps and small nudges pass through as they are.
  void _stepErg(int goal, Duration dt, {required bool snap}) {
    final cur = _erg;
    if (snap || cur == null) {
      _erg = goal.toDouble();
      _ergRate = null;
      return;
    }
    final gap = goal - cur;
    if (gap.abs() < 0.5) {
      _erg = goal.toDouble();
      _ergRate = null;
      return;
    }
    // Dropping to the restart load happens at once: the rider has stopped.
    if (stopped && gap < 0) {
      _erg = goal.toDouble();
      _ergRate = null;
      return;
    }
    _ergRate ??= math.max(gap.abs() / transitionSec, minRampRate);
    final step = _ergRate! * dt.inMicroseconds / 1e6;
    _erg = step >= gap.abs() ? goal.toDouble() : cur + step * gap.sign;
    if (_erg == goal.toDouble()) _ergRate = null;
  }

  void _syncTrainer({
    bool force = false,
    bool snap = false,
    Duration dt = Duration.zero,
  }) {
    final target = targetWatts;
    if (target == null) {
      _erg = null;
      _ergRate = null;
    } else {
      if (_erg == null && !snap) {
        // Coming out of free ride: start from what the rider pushes now.
        final p = readMetrics().power;
        if (p != null && p > 0) _erg = p.toDouble();
      }
      _stepErg(stopped ? restartWatts : target, dt, snap: snap);
    }
    final ready = trainer.trainerReady;
    // A trainer that just came back forgot its target: send it again.
    if (ready && !_wasReady) force = true;
    _wasReady = ready;
    if (!ready) return;
    final w = commandedWatts;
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
