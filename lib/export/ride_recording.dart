/// A recorded indoor ride, independent of BLE and of the workout player.
///
/// The player (or any other caller) feeds one [RideSample] per second into a
/// [RideRecorder]. The finished [RideRecording] can be encoded as a FIT file
/// (see `fit_encoder.dart`) and uploaded to Strava.
library;

import 'dart:math' as math;

import 'speed_profile.dart';

/// One data point, normally taken once per second.
class RideSample {
  const RideSample({
    required this.time,
    this.powerWatts,
    this.cadenceRpm,
    this.speedKmh,
    this.heartRateBpm,
    this.altitudeMeters,
    required this.distanceMeters,
  });

  final DateTime time;
  final int? powerWatts;
  final double? cadenceRpm;
  final double? speedKmh;
  final int? heartRateBpm;

  /// Only when riding a route.
  final double? altitudeMeters;

  /// Cumulative distance since the start of the ride.
  final double distanceMeters;
}

/// A span in which the ride was paused (timer stopped).
class RidePause {
  const RidePause(this.start, this.end);
  final DateTime start;
  final DateTime end;
  Duration get duration => end.difference(start);
}

/// A finished ride.
class RideRecording {
  RideRecording({
    required this.start,
    required this.end,
    required List<RideSample> samples,
    List<RidePause> pauses = const [],
    this.name,
    this.description,
    this.ftpWatts,
  }) : samples = List.unmodifiable(samples),
       pauses = List.unmodifiable(pauses);

  final DateTime start;
  final DateTime end;
  final List<RideSample> samples;
  final List<RidePause> pauses;

  /// Suggested activity name, e.g. the workout title.
  final String? name;
  final String? description;

  /// FTP at the time of the ride; enables NP/IF/TSS in the summary.
  final int? ftpWatts;

  Duration get elapsed => end.difference(start);

  Duration get timerTime =>
      pauses.fold(elapsed, (total, p) => total - p.duration);

  double get distanceMeters =>
      samples.isEmpty ? 0 : samples.last.distanceMeters;

  RideSummary get summary => RideSummary.of(this);
}

/// Averages and maxima, computed from the samples.
class RideSummary {
  const RideSummary({
    this.avgPower,
    this.maxPower,
    this.normalizedPower,
    this.avgHeartRate,
    this.maxHeartRate,
    this.avgCadence,
    this.maxCadence,
    this.avgSpeedKmh,
    this.maxSpeedKmh,
    this.kilojoules = 0,
    this.intensityFactor,
    this.tss,
  });

  final int? avgPower;
  final int? maxPower;
  final int? normalizedPower;
  final int? avgHeartRate;
  final int? maxHeartRate;
  final int? avgCadence;
  final int? maxCadence;
  final double? avgSpeedKmh;
  final double? maxSpeedKmh;
  final double kilojoules;
  final double? intensityFactor;
  final double? tss;

  /// Cycling calories are close to kJ of work (≈24 % efficiency × 4.184).
  int get calories => kilojoules.round();

  static RideSummary of(RideRecording ride) {
    final s = ride.samples;
    // Zeros count toward power and cadence averages (coasting is real data),
    // but only samples where a sensor delivered a value are considered.
    final power = [for (final x in s) ?x.powerWatts];
    final hr = [for (final x in s) ?x.heartRateBpm];
    final cad = [for (final x in s) ?x.cadenceRpm];
    final speed = [for (final x in s) ?x.speedKmh];

    final np = _normalizedPower(power);
    final ftp = ride.ftpWatts;
    double? intensity;
    double? tss;
    if (np != null && ftp != null && ftp > 0) {
      intensity = np / ftp;
      tss = ride.timerTime.inSeconds * np * intensity / (ftp * 3600) * 100;
    }

    final avgSpeed = ride.timerTime.inSeconds > 0 && ride.distanceMeters > 0
        ? ride.distanceMeters / ride.timerTime.inSeconds * 3.6
        : _avg(speed);

    return RideSummary(
      avgPower: _avg(power)?.round(),
      maxPower: power.isEmpty ? null : power.reduce(_max),
      normalizedPower: np,
      avgHeartRate: _avg(hr)?.round(),
      maxHeartRate: hr.isEmpty ? null : hr.reduce(_max),
      avgCadence: _avg(cad)?.round(),
      maxCadence: cad.isEmpty ? null : cad.reduce(_maxD).round(),
      avgSpeedKmh: avgSpeed,
      maxSpeedKmh: speed.isEmpty ? null : speed.reduce(_maxD),
      kilojoules: power.fold<int>(0, (a, b) => a + b) / 1000,
      intensityFactor: intensity,
      tss: tss,
    );
  }

  static int _max(int a, int b) => a > b ? a : b;
  static double _maxD(double a, double b) => a > b ? a : b;

  static double? _avg(List<num> v) =>
      v.isEmpty ? null : v.fold<num>(0, (a, b) => a + b) / v.length;

  /// 30 s rolling average, raised to the 4th power, averaged, 4th root.
  /// Assumes 1 Hz samples.
  static int? _normalizedPower(List<int> power) {
    const window = 30;
    if (power.length < window) return null;
    var sum = 0;
    for (var i = 0; i < window; i++) {
      sum += power[i];
    }
    var acc = 0.0;
    var n = 0;
    for (var i = window; ; i++) {
      final avg = sum / window;
      acc += avg * avg * avg * avg;
      n++;
      if (i >= power.length) break;
      sum += power[i] - power[i - window];
    }
    return _root4(acc / n).round();
  }

  static double _root4(double x) => x <= 0 ? 0 : math.sqrt(math.sqrt(x));
}

/// Collects samples while riding.
///
/// Call [start] once, then [addSample] about once per second with the
/// latest sensor values. [pause]/[resume] stop and restart the timer.
/// [finish] returns the [RideRecording].
class RideRecorder {
  RideRecorder({DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;

  /// When set, speed and distance come from the power through this
  /// profile ("as fast as on a flat road") instead of the trainer's own
  /// speed value, which depends on its brand-specific virtual gearing.
  SpeedProfile? speedProfile;
  double _virtualSpeedMs = 0;

  final List<RideSample> _samples = [];
  final List<RidePause> _pauses = [];
  DateTime? _start;
  DateTime? _pausedAt;
  DateTime? _lastSampleTime;
  double _distance = 0;

  bool get isRecording => _start != null && _pausedAt == null;
  bool get isPaused => _pausedAt != null;
  int get sampleCount => _samples.length;
  double get distanceMeters => _distance;

  void start() {
    _start ??= _clock();
  }

  void pause() {
    if (_start != null && _pausedAt == null) _pausedAt = _clock();
  }

  void resume() {
    final p = _pausedAt;
    if (p == null) return;
    _pauses.add(RidePause(p, _clock()));
    _pausedAt = null;
    _lastSampleTime = null; // no distance across the pause
    _virtualSpeedMs = 0; // standing start after a pause
  }

  /// Records the current sensor values. Ignored while paused or not started.
  ///
  /// Distance is integrated from [speedKmh] over the time since the last
  /// sample (capped at 5 s so a stalled stream does not invent distance),
  /// unless the caller knows it: [distanceMeters] since the start.
  void addSample({
    int? powerWatts,
    double? cadenceRpm,
    double? speedKmh,
    int? heartRateBpm,
    double? distanceMeters,
    double? altitudeMeters,
  }) {
    if (!isRecording) return;
    final now = _clock();
    final last = _lastSampleTime;
    final dt = last == null
        ? null
        : (now.difference(last).inMilliseconds / 1000.0).clamp(0.0, 5.0);
    final profile = speedProfile;
    if (distanceMeters != null) {
      _distance = distanceMeters;
    } else if (profile != null) {
      // Average of start and end speed over the step for the distance.
      final before = _virtualSpeedMs;
      _virtualSpeedMs = profile.step(before, powerWatts ?? 0, dt ?? 1);
      if (dt != null) _distance += (before + _virtualSpeedMs) / 2 * dt;
      speedKmh = _virtualSpeedMs * 3.6;
    } else if (dt != null && speedKmh != null) {
      _distance += speedKmh / 3.6 * dt;
    }
    _lastSampleTime = now;
    _samples.add(
      RideSample(
        time: now,
        powerWatts: powerWatts,
        cadenceRpm: cadenceRpm,
        speedKmh: speedKmh,
        heartRateBpm: heartRateBpm,
        altitudeMeters: altitudeMeters,
        distanceMeters: _distance,
      ),
    );
  }

  /// Everything recorded so far, as JSON, for the crash checkpoint
  /// (see `lib/recovery/`). Samples are compact arrays:
  /// [epoch ms, power, cadence, speed, heart rate, distance],
  /// plus the altitude when riding a route.
  Map<String, dynamic> toJson() => {
    'start': _start?.millisecondsSinceEpoch,
    'pausedAt': _pausedAt?.millisecondsSinceEpoch,
    'distance': _distance,
    'pauses': [
      for (final p in _pauses)
        [p.start.millisecondsSinceEpoch, p.end.millisecondsSinceEpoch],
    ],
    'samples': [
      for (final s in _samples)
        [
          s.time.millisecondsSinceEpoch,
          s.powerWatts,
          s.cadenceRpm,
          s.speedKmh,
          s.heartRateBpm,
          s.distanceMeters,
          ?s.altitudeMeters,
        ],
    ],
  };

  /// Continues a recording saved with [toJson]. A ride that was running
  /// when it was saved counts as paused from [pausedAt] on (normally the
  /// time of the checkpoint), so the gap until it resumes is a pause.
  factory RideRecorder.fromJson(
    Map<String, dynamic> j, {
    DateTime? pausedAt,
    DateTime Function()? clock,
  }) {
    DateTime? at(Object? ms) =>
        ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms as int);
    final r = RideRecorder(clock: clock);
    r._start = at(j['start']);
    r._distance = (j['distance'] as num?)?.toDouble() ?? 0;
    for (final p in (j['pauses'] as List? ?? const [])) {
      final l = p as List;
      r._pauses.add(RidePause(at(l[0])!, at(l[1])!));
    }
    for (final x in (j['samples'] as List? ?? const [])) {
      final l = x as List;
      r._samples.add(
        RideSample(
          time: at(l[0])!,
          powerWatts: (l[1] as num?)?.toInt(),
          cadenceRpm: (l[2] as num?)?.toDouble(),
          speedKmh: (l[3] as num?)?.toDouble(),
          heartRateBpm: (l[4] as num?)?.toInt(),
          distanceMeters: (l[5] as num).toDouble(),
          altitudeMeters: l.length > 6 ? (l[6] as num).toDouble() : null,
        ),
      );
    }
    if (r._start != null) {
      var paused = at(j['pausedAt']) ?? pausedAt;
      if (paused == null && r._samples.isNotEmpty) {
        paused = r._samples.last.time;
      }
      r._pausedAt = paused ?? r._start;
    }
    return r;
  }

  RideRecording finish({String? name, String? description, int? ftpWatts}) {
    final start = _start;
    if (start == null) {
      throw StateError('RideRecorder.finish() called before start()');
    }
    final now = _clock();
    if (_pausedAt != null) {
      // A ride ending while paused ends at the pause.
      _pauses.add(RidePause(_pausedAt!, now));
      _pausedAt = null;
    }
    return RideRecording(
      start: start,
      end: now,
      samples: _samples,
      pauses: _pauses,
      name: name,
      description: description,
      ftpWatts: ftpWatts,
    );
  }
}
