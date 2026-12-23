import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../export/speed_profile.dart';
import '../player/workout_player.dart';
import '../workouts/workout.dart';
import 'route_player.dart';
import 'route_profile.dart';
import 'route_ride.dart';

/// Where a workout is on its route.
///
/// The workout stays in charge: the trainer holds its target watts (ERG) and
/// never gets the grade. The route is the setting, and the pedalled power
/// moves the bike along it, slower uphill and faster downhill. A route that
/// is shorter than the workout starts over.
class WorkoutRoute {
  WorkoutRoute({required this.route, required this.physics});

  final RouteProfile route;

  /// Weight and air drag of the rider, for the speed.
  final SpeedProfile physics;

  /// Metres ridden, over all laps.
  double ridden = 0;

  /// Metres climbed so far.
  double climbed = 0;
  double speedMs = 0;

  /// Finished laps.
  int get laps => (ridden / route.lengthM).floor();

  /// Position on the route in metres.
  double get position => ridden - laps * route.lengthM;
  double get progress => (position / route.lengthM).clamp(0.0, 1.0);
  double get grade => route.gradeAt(position);

  /// Height for the recording. A route that ends higher or lower than it
  /// starts goes on from there in the next lap, so that starting over is no
  /// cliff that Strava would count as climbing. Many laps downhill stop at
  /// [_lowest], as FIT files cannot go much deeper.
  double get altitude => math.max(_lowest, _height);

  static const _lowest = -400.0;

  double get _height =>
      route.elevationAt(position) +
      laps * (route.elevationAt(route.lengthM) - route.elevationAt(0));

  void advance(double seconds, int watts) {
    final before = speedMs, from = _height;
    speedMs = math.min(
      physics.step(before, watts, seconds, gradePercent: grade),
      RoutePlayer.maxSpeedMs,
    );
    ridden += (before + speedMs) / 2 * seconds;
    climbed += math.max(0, _height - from);
  }

  void restore({required double ridden, required double climbed}) {
    this.ridden = ridden;
    this.climbed = climbed;
  }
}

/// A workout on a route, as the picture of the road sees it.
class WorkoutRouteRide implements RouteRide {
  WorkoutRouteRide(this.player) : _route = player.route!;

  final WorkoutPlayer player;
  final WorkoutRoute _route;

  @override
  RouteProfile get route => _route.route;
  @override
  int get ftp => player.ftp;
  @override
  PlayerState get state => player.state;
  @override
  double get distance => _route.position;
  @override
  double get speedMs => _route.speedMs;
  @override
  ({int? power, double? cadence, int? heartRate, double? speed}) Function()
  get readMetrics => player.readMetrics;

  @override
  void addListener(VoidCallback listener) => player.addListener(listener);
  @override
  void removeListener(VoidCallback listener) => player.removeListener(listener);
}

/// How far [workout] gets on [route] when ridden as planned, in metres.
double estimateWorkoutDistance(
  Workout workout,
  RouteProfile route,
  SpeedProfile physics,
  int ftp,
) {
  /// Free parts have no target; most are ridden easy.
  const freeOfFtp = 0.6;
  final r = WorkoutRoute(route: route, physics: physics);
  for (var t = 0; t < workout.durationSec; t++) {
    final target = workout.targetAt(t.toDouble()) ?? freeOfFtp;
    r.advance(1, (target * ftp).round());
  }
  return r.ridden;
}
