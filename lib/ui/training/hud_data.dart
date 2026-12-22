/// Plain data the training overlay shows. The workout player fills this in
/// once per tick; the HUD widgets have no other dependencies, so they can be
/// built and tested without a trainer or a running workout.
library;

/// One block of the workout profile. [start] and [end] are fractions of FTP
/// (equal for steady blocks, different for ramps).
class HudSegment {
  const HudSegment(this.duration, this.start, [double? end])
    : end = end ?? start;

  final Duration duration;
  final double start;
  final double end;
}

/// Measured values at second [t] of the workout; null while no sensor
/// delivered them.
class HudSample {
  const HudSample(this.t, {this.power, this.heartRate});

  final int t;
  final int? power;
  final int? heartRate;
}

class TrainingHudData {
  const TrainingHudData({
    required this.workoutName,
    required this.ftp,
    required this.segments,
    required this.elapsed,
    required this.intervalName,
    required this.intervalRemaining,
    required this.targetPower,
    this.nextIntervalName,
    this.nextTargetPower,
    this.power,
    this.heartRate,
    this.cadence,
    this.cue,
    this.paused = false,
    this.trace = const [],
  });

  final String workoutName;
  final int ftp;
  final List<HudSegment> segments;

  /// Time since the start of the workout.
  final Duration elapsed;

  final String intervalName;
  final Duration intervalRemaining;

  /// Current ERG target in watts.
  final int targetPower;

  final String? nextIntervalName;
  final int? nextTargetPower;

  /// Live values; null while no sensor delivers them.
  final int? power;
  final int? heartRate;
  final double? cadence;

  /// Coach text for the current moment, null when there is none.
  final String? cue;

  final bool paused;

  /// What was ridden so far, ordered by time. Skipped parts are missing.
  final List<HudSample> trace;

  Duration get total =>
      segments.fold(Duration.zero, (sum, s) => sum + s.duration);

  Duration get remaining => total - elapsed;

  double get progress {
    final t = total.inMilliseconds;
    return t == 0 ? 0 : (elapsed.inMilliseconds / t).clamp(0.0, 1.0);
  }
}
