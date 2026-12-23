/// How the rider moves: turns cadence, power, speed, grade and the bends of
/// the road into a pose that changes smoothly from frame to frame.
///
/// Both cameras use it. From behind it moves the drawn figure, in first
/// person the eyes.
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';

class RiderMotion extends ChangeNotifier {
  /// Stands at the roadside with one foot on the ground.
  RiderMotion();

  /// A still picture of someone riding, for previews.
  RiderMotion.riding({
    this.crank = 0.9,
    this.lean = 0,
    this.standing = 0,
    this.tuck = 0,
    this.glance = 0,
    this.effort = 0.6,
    this.wheel = 0.4,
  }) : stopped = 0,
       _cadence = 85;

  /// Angle of the right crank in radians: 0 is on top, then forward.
  double crank = 2.4;

  /// Angle of the wheels.
  double wheel = 0;

  /// Tilt in a bend in radians, right is positive.
  double lean = 0;

  /// Out of the saddle, 0..1.
  double standing = 0;

  /// Low over the bars on a fast descent, 0..1.
  double tuck = 0;

  /// One foot on the ground, 0..1.
  double stopped = 1;

  /// Looking around at the scenery: turn of the head in radians.
  double glance = 0;

  /// How hard the rider pushes, 0..1.
  double effort = 0;

  double _cadence = 0;
  double get cadence => _cadence;

  bool _wantsToStand = false;
  double _sinceChange = 0;
  double _time = 0;

  static const maxLean = 0.6;

  /// Without a cadence sensor the legs turn at this pace under power.
  static const _assumedCadence = 80.0;

  /// The force on the pedals at FTP and this cadence counts as 1.
  static const _forceCadence = 85.0;

  /// Nothing moves any more, so no new frames are needed.
  bool get settled =>
      _cadence < 1 &&
      stopped > 0.995 &&
      lean.abs() < 0.003 &&
      standing < 0.005 &&
      tuck < 0.005 &&
      glance.abs() < 0.005;

  /// Moves on by [dt] seconds. [curvature] is the bend of the road in radians
  /// per metre, right is positive. [grade] is in percent, [speed] in m/s.
  void advance(
    double dt, {
    required bool riding,
    required double speed,
    required double grade,
    required double curvature,
    required int ftp,
    int? power,
    double? cadence,
  }) {
    // After a hiccup, continue from here instead of jumping.
    dt = dt.clamp(0.0, 0.1);
    _time += dt;
    _sinceChange += dt;
    final watts = riding ? (power ?? 0) : 0;
    final pedalling = !riding
        ? 0.0
        : (cadence ?? (watts > 20 ? _assumedCadence : 0.0)).clamp(0.0, 200.0);
    _cadence = _ease(_cadence, pedalling, dt, 0.25);
    if (pedalling == 0 && _cadence < 3) _cadence = 0;
    wheel = (wheel + speed / 0.34 * dt) % (2 * math.pi);

    final force = pedalling < 25
        ? 0.0
        : watts / ftp * _forceCadence / pedalling;
    effort = _ease(effort, (force / 1.5).clamp(0.0, 1.0), dt, 0.6);
    _decide(force, watts / ftp, grade, pedalling);
    standing = _ease(standing, _wantsToStand ? 1 : 0, dt, 0.28);

    final still = speed < 0.3 && pedalling == 0;
    stopped = _ease(stopped, still ? 1 : 0, dt, 0.25);
    tuck = _ease(
      tuck,
      speed > 11 && grade < -2 && pedalling < 40 ? 1 : 0,
      dt,
      0.7,
    );

    // The tilt that keeps a bike upright in a bend, exaggerated so it shows.
    final needed = math.atan(speed * speed * curvature / 9.81 * 2);
    lean = _ease(lean, needed.clamp(-maxLean, maxLean), dt, 0.35);

    _turnCrank(dt, pedalling);
    glance = _ease(glance, _glanceTarget(speed), dt, 0.35);
    notifyListeners();
  }

  /// Out of the saddle for sprints and when the gear gets heavy, and every
  /// now and then on a steep climb to loosen up. Holds each decision for a
  /// while, as real riders do.
  void _decide(double force, double intensity, double grade, double pedalling) {
    if (pedalling < 25) {
      if (_wantsToStand) _change();
      return;
    }
    if (_wantsToStand) {
      final enough =
          _sinceChange > 9 || (_sinceChange > 3 && grade < 3 && force < 1.2);
      if (enough && force < 1.7 && intensity < 1.5) _change();
      return;
    }
    if (_sinceChange < 2) return;
    final heavy = force > 1.5 || intensity > 1.6;
    final loosenUp = grade > 5 && _sinceChange > 35 && intensity > 0.4;
    if (heavy || loosenUp) _change();
  }

  void _change() {
    _wantsToStand = !_wantsToStand;
    _sinceChange = 0;
  }

  void _turnCrank(double dt, double pedalling) {
    const full = 2 * math.pi;
    if (_cadence > 0) {
      crank = (crank + _cadence / 60 * full * dt) % full;
      return;
    }
    if (stopped > 0.5) return;
    // Coasting: pedals level, or the outer one down in a bend. The crank can
    // only be turned forward.
    final rest = lean > 0.12 ? 0.0 : (lean < -0.12 ? math.pi : math.pi / 2);
    final ahead = (rest - crank) % full;
    if (ahead < 0.02 || ahead > full - 0.05) return;
    crank = (crank + math.min(ahead, 4 * dt)) % full;
  }

  double _glanceTarget(double speed) {
    if (speed < 2 || standing > 0.3 || tuck > 0.3 || effort > 0.85) return 0;
    if (lean.abs() > 0.15) return 0;
    final t = _time % 26;
    return t > 14 && t < 16.5 ? -1.0 : (t > 23 && t < 24.5 ? 0.6 : 0);
  }

  static double _ease(double from, double to, double dt, double seconds) =>
      from + (to - from) * (1 - math.exp(-dt / seconds));

  // ---- The eyes in first person ----

  /// Sideways in metres: with each push of the legs, and into the bend.
  double get eyeSide =>
      push * (0.03 + 0.03 * effort + 0.13 * standing) + math.sin(lean) * 0.7;

  /// Up and down in metres, twice per turn of the crank.
  double get eyeUp =>
      turning *
          math.cos(2 * crank) *
          (0.010 + 0.014 * effort + 0.035 * standing) +
      0.22 * standing -
      0.18 * tuck -
      (1 - math.cos(lean)) * 1.2;

  /// Tilt of the picture in radians, right is positive.
  double get eyeRoll =>
      lean * 0.38 + push * (0.003 + 0.004 * effort + 0.016 * standing);

  /// Looks a little into the bend, in radians.
  double get eyeTurn => lean * 0.25;

  /// To the side of the leg that pushes, -1..1.
  double get push => turning * math.sin(crank);

  /// Fades the pedalling movements out when the legs stop.
  double get turning => (_cadence / 40).clamp(0.0, 1.0);
}
