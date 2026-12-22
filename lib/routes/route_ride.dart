import 'package:flutter/foundation.dart';

import '../player/workout_player.dart' show PlayerState;
import 'route_profile.dart';

/// What the picture of the road needs to know about a ride: a ride on a
/// route by its grade (`RoutePlayer`), or a workout with a route as its
/// setting (`WorkoutRouteRide`). Notifies when the rider has moved.
abstract interface class RouteRide implements Listenable {
  RouteProfile get route;
  int get ftp;
  PlayerState get state;

  /// Position on the route in metres.
  double get distance;
  double get speedMs;

  ({int? power, double? cadence, int? heartRate, double? speed}) Function()
  get readMetrics;
}
