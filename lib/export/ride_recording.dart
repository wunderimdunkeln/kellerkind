/// A recorded indoor ride, independent of BLE and of the workout player.
///
/// The player (or any other caller) feeds one [RideSample] per second into a
/// [RideRecorder]. The finished [RideRecording] can be encoded as a FIT file
/// (see `fit_encoder.dart`) and uploaded to Strava.
library;

import 'dart:math' as math;

/// One data point, normally taken once per second.
class RideSample {
  const RideSample({
    required this.time,
    this.powerWatts,
    this.cadenceRpm,
    this.speedKmh,
    this.heartRateBpm,
    required this.distanceMeters,
  });

  final DateTime time;
  final int? powerWatts;
  final double? cadenceRpm;
  final double? speedKmh;
  final int? heartRateBpm;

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
  }

  /// Records the current sensor values. Ignored while paused or not started.
  ///
  /// Distance is integrated from [speedKmh] over the time since the last
  /// sample (capped at 5 s so a stalled stream does not invent distance).
  void addSample({
    int? powerWatts,
    double? cadenceRpm,
    double? speedKmh,
    int? heartRateBpm,
  }) {
    if (!isRecording) return;
    final now = _clock();
    final last = _lastSampleTime;
    if (last != null && speedKmh != null) {
      final dt = now.difference(last).inMilliseconds / 1000.0;
      _distance += speedKmh / 3.6 * dt.clamp(0, 5);
    }
    _lastSampleTime = now;
    _samples.add(
      RideSample(
        time: now,
        powerWatts: powerWatts,
        cadenceRpm: cadenceRpm,
        speedKmh: speedKmh,
        heartRateBpm: heartRateBpm,
        distanceMeters: _distance,
      ),
    );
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
