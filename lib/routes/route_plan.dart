/// The course of a route on the ground, as a smooth curve through its points.
///
/// Everything beside the road is given as distance along the route and metres
/// beside it. This curve turns that into a fixed place on the map and back,
/// so things keep their real positions to each other, also in bends.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'route_profile.dart';

/// A place or direction on the map: metres to the north and to the east.
typedef MapPoint = (double, double);

class RoutePlan {
  /// Points [stepM] apart; the first one lies [startM] along the route.
  RoutePlan(this.north, this.east, this.stepM, {this.startM = 0})
    : assert(north.length == east.length && north.length >= 2);

  factory RoutePlan.of(RouteProfile r) {
    final n = r.elevation.length;
    final north = Float64List(n), east = Float64List(n);
    final track = r.track;
    var heading = 0.0;
    for (var i = 1; i < n; i++) {
      if (track == null) {
        heading += r.bends[i - 1] * math.pi / 180;
        north[i] = north[i - 1] + math.cos(heading) * r.stepM;
        east[i] = east[i - 1] + math.sin(heading) * r.stepM;
      } else {
        final dLat = track.lat[i] - track.lat[i - 1];
        final dLng = track.lng[i] - track.lng[i - 1];
        north[i] = north[i - 1] + dLat * metresPerDegree;
        east[i] =
            east[i - 1] +
            dLng * metresPerDegree * math.cos(track.lat[i] * math.pi / 180);
      }
    }
    return RoutePlan(north, east, r.stepM);
  }

  static const metresPerDegree = 111320.0;

  final Float64List north, east;
  final double stepM;
  final double startM;

  /// The weights of a uniform cubic B-spline: the curve cuts corners a little,
  /// as a rider does, and never turns in a jerk.
  static double _curve(Float64List v, int i, double t) {
    final last = v.length - 1;
    final p1 = v[i], p2 = v[i + 1];
    // Beyond the ends the road goes straight on.
    final p0 = i == 0 ? 2 * p1 - p2 : v[i - 1];
    final p3 = i + 1 == last ? 2 * p2 - p1 : v[i + 2];
    final u = 1 - t;
    return (u * u * u * p0 +
            (3 * t * t * t - 6 * t * t + 4) * p1 +
            (3 * u * u * u - 6 * u * u + 4) * p2 +
            t * t * t * p3) /
        6;
  }

  static double _slope(Float64List v, int i, double t) {
    final last = v.length - 1;
    final p1 = v[i], p2 = v[i + 1];
    final p0 = i == 0 ? 2 * p1 - p2 : v[i - 1];
    final p3 = i + 1 == last ? 2 * p2 - p1 : v[i + 2];
    final u = 1 - t;
    return (-u * u * p0 +
            (3 * t * t - 4 * t) * p1 +
            (1 + 2 * t - 3 * t * t) * p2 +
            t * t * p3) /
        2;
  }

  (int, double) _find(double at) {
    final x = ((at - startM) / stepM).clamp(0.0, north.length - 1.0);
    final i = math.min(x.floor(), north.length - 2);
    return (i, x - i);
  }

  /// The middle of the road.
  MapPoint roadAt(double at) {
    final (i, t) = _find(at);
    var n = _curve(north, i, t), e = _curve(east, i, t);
    final over = at - (startM + (i + t) * stepM);
    if (over.abs() > 1e-6) {
      final (dn, de) = forwardAt(at);
      n += dn * over;
      e += de * over;
    }
    return (n, e);
  }

  /// Direction of the road, one metre long.
  MapPoint forwardAt(double at) {
    final (i, t) = _find(at);
    final n = _slope(north, i, t), e = _slope(east, i, t);
    final length = math.sqrt(n * n + e * e);
    if (length > 0.01 * stepM) return (n / length, e / length);
    // The track stands still here: the direction it had before.
    for (var k = i; k > 0; k--) {
      final dn = north[k] - north[k - 1], de = east[k] - east[k - 1];
      final d = math.sqrt(dn * dn + de * de);
      if (d > 0.1) return (dn / d, de / d);
    }
    return (1, 0);
  }

  /// A place [lateral] metres to the right of the road.
  MapPoint placeAt(double at, double lateral) {
    final (n, e) = roadAt(at);
    final (dn, de) = forwardAt(at);
    return (n - de * lateral, e + dn * lateral);
  }

  /// Metres on the ground [lateral] beside the road for each metre along the
  /// road. In the middle of a bend this is 0: the whole bend meets there.
  double spreadAt(double at, double lateral) {
    final (n0, e0) = forwardAt(at - 0.5);
    final (n1, e1) = forwardAt(at + 0.5);
    return 1 - (n0 * e1 - e0 * n1) * lateral;
  }

  /// The other way round: improves the guess [at] to the place on the road
  /// next to a point, and tells how far to the right of it the point is.
  (double, double) besideAt(MapPoint p, double at) {
    // Beyond the ends the road goes straight on, beside its last point.
    at = at.clamp(startM, startM + (north.length - 1) * stepM);
    var s = at;
    for (var k = 0; k < 8; k++) {
      final (n, e) = roadAt(s);
      final (dn, de) = forwardAt(s);
      final right = (p.$2 - e) * dn - (p.$1 - n) * de;
      // In a bend the road beside the point is shorter or longer.
      final ahead =
          ((p.$1 - n) * dn + (p.$2 - e) * de) /
          math.max(0.1, spreadAt(s, right));
      if (ahead.abs() < 0.001) break;
      s = (s + ahead.clamp(-stepM / 4, stepM / 4)).clamp(
        math.max(startM, at - stepM / 3),
        math.min(startM + (north.length - 1) * stepM, at + stepM / 3),
      );
    }
    final (n, e) = roadAt(s);
    final (dn, de) = forwardAt(s);
    return (s, (p.$2 - e) * dn - (p.$1 - n) * de);
  }
}
