import 'dart:math' as math;

/// How fast a rider goes on a flat road at a given power.
///
/// Classic road-cycling model: power goes into air drag
/// (½·ρ·CdA·v³) and rolling resistance (Crr·m·g·v) after drivetrain
/// losses. [cdA] is fitted from the rider's own outdoor rides (see
/// `lib/coach/speed_from_strava.dart`); the rest are typical values.
class SpeedProfile {
  const SpeedProfile({
    required this.cdA,
    required this.massKg,
    this.crr = defaultCrr,
    this.ridesUsed = 0,
  });

  /// Typical values for a road bike on the hoods, used when there are not
  /// enough outdoor rides with a power meter to fit [cdA].
  factory SpeedProfile.standard({double? riderKg}) => SpeedProfile(
    cdA: defaultCdA,
    massKg: (riderKg ?? defaultRiderKg) + bikeKg,
  );

  static const defaultCdA = 0.36;
  static const defaultCrr = 0.005;
  static const defaultRiderKg = 75.0;
  static const bikeKg = 9.0;
  static const airDensity = 1.2; // kg/m³, ~20 °C near sea level
  static const drivetrainEfficiency = 0.975;
  static const g = 9.81;

  /// Air drag area in m².
  final double cdA;

  /// Rolling resistance coefficient.
  final double crr;

  /// Rider plus bike.
  final double massKg;

  /// Outdoor rides [cdA] was fitted from; 0 means [standard] values.
  final int ridesUsed;

  bool get isFitted => ridesUsed > 0;

  double _resistance(double v) =>
      0.5 * airDensity * cdA * v * v + crr * massKg * g; // N

  /// Steady speed in km/h when holding [watts] on a flat road.
  double steadyKmh(num watts) {
    final p = watts * drivetrainEfficiency;
    if (p <= 0) return 0;
    var lo = 0.0, hi = 40.0; // m/s
    for (var i = 0; i < 60; i++) {
      final mid = (lo + hi) / 2;
      if (_resistance(mid) * mid < p) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    return lo * 3.6;
  }

  /// Wind resistance as trainers want it: ½·air density·CdA in kg/m.
  double get windKgM => 0.5 * airDensity * cdA;

  /// Speed in m/s after riding [dt] seconds at [watts] starting from
  /// [speedMs]. Includes inertia, so the bike rolls on when power drops
  /// and takes a few seconds to get up to speed, like on the road.
  ///
  /// On a slope of [gradePercent] gravity pulls or pushes as well. The bike
  /// stops on a climb without power; it never rolls backwards.
  double step(double speedMs, num watts, double dt, {double gradePercent = 0}) {
    var v = speedMs;
    final slope = massKg * g * math.sin(math.atan(gradePercent / 100)); // N
    final p = math.max(0, watts) * drivetrainEfficiency;
    const sub = 0.25;
    for (var t = 0.0; t < dt - 1e-9; t += sub) {
      final h = math.min(sub, dt - t);
      // Kinetic energy balance keeps this stable from a standstill.
      var e = 0.5 * massKg * v * v;
      e += (p - (_resistance(v) + slope) * v) * h;
      v = e <= 0 ? 0 : math.sqrt(2 * e / massKg);
    }
    return v;
  }

  /// Drag area that explains holding [watts] at [speedMs] on the flat,
  /// or null if the numbers can't be (e.g. too little power for the speed).
  static double? cdAFor({
    required double watts,
    required double speedMs,
    required double massKg,
    double crr = defaultCrr,
  }) {
    if (speedMs <= 0) return null;
    final aero = watts * drivetrainEfficiency - crr * massKg * g * speedMs;
    if (aero <= 0) return null;
    return aero / (0.5 * airDensity * speedMs * speedMs * speedMs);
  }
}
