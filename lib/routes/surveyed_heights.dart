/// Elevations from laser surveys of the terrain, for the points of a route
/// that lie on a road. Strava's own come from the barometer of the bike
/// computer or from its map, and need so much smoothing that short ramps
/// disappear.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'environment/elevation_grid.dart';
import 'environment/environment_loader.dart';
import 'road_matcher.dart';
import 'route_profile.dart';

/// The height of the ground at every point of [track] in metres; NaN where
/// there is no survey.
Future<Float64List> loadSurvey(
  RouteTrack track,
  EnvironmentSource source, {
  bool Function()? cancelled,
}) async {
  const zoom = EnvironmentSource.surveyZoom;
  const size = EnvironmentSource.surveyTileSize;
  final points = <TileId, List<int>>{};
  for (var i = 0; i < track.length; i++) {
    final p = tilePosition(track.lat[i], track.lng[i], zoom);
    final id = (z: zoom, x: p.x.floor() % (1 << zoom), y: p.y.floor());
    (points[id] ??= []).add(i);
  }
  final out = Float64List(track.length)..fillRange(0, track.length, double.nan);
  final open = points.keys.toList();
  var next = 0;
  // A decoded tile takes 1 MB, so each is dropped once it is read.
  Future<void> worker() async {
    while (next < open.length && !(cancelled?.call() ?? false)) {
      final id = open[next++];
      final heights = await source.survey(id);
      if (heights == null) continue;
      for (final i in points[id]!) {
        final p = tilePosition(track.lat[i], track.lng[i], zoom);
        // Values stand for the middle of a pixel. At the edge of the tile the
        // outermost ones count, half a pixel (3 m) off at most.
        final x = ((p.x - p.x.floor()) * size - 0.5).clamp(0.0, size - 1.0);
        final y = ((p.y - p.y.floor()) * size - 0.5).clamp(0.0, size - 1.0);
        final x0 = math.min(x.floor(), size - 2);
        final y0 = math.min(y.floor(), size - 2);
        final fx = x - x0, fy = y - y0;
        double row(int r) =>
            heights[r * size + x0] * (1 - fx) + heights[r * size + x0 + 1] * fx;
        out[i] = row(y0) * (1 - fy) + row(y0 + 1) * fy;
      }
    }
  }

  await Future.wait([
    for (var i = 0; i < EnvironmentSource.parallel; i++) worker(),
  ]);
  return out;
}

/// Half width of the smoothing. The survey itself is exact to a few
/// decimetres; this only evens out where the road leaves the middle line.
const _smoothingM = 20.0;

/// Steeper is no road: a wall beside it, or a bridge the map does not know.
const _cliff = 0.35;

/// [route] with the heights of [survey] wherever it is on a road ([ground]).
///
/// Bridges and tunnels go straight from one end to the other. Elsewhere the
/// recorded elevation stays, moved up or down to meet the survey at both
/// ends, so there is never a step.
RouteProfile useSurvey(
  RouteProfile route,
  Float64List survey,
  List<Ground> ground,
) {
  final n = route.elevation.length;
  final known = [
    for (var i = 0; i < n; i++) ground[i] == Ground.road && !survey[i].isNaN,
  ];
  // Both sides of a cliff go, and again what is left between two of them,
  // until the rest can be ridden.
  for (var found = true; found;) {
    found = false;
    var last = -1;
    for (var i = 0; i < n; i++) {
      if (!known[i]) continue;
      if (last >= 0 &&
          (survey[i] - survey[last]).abs() >
              _cliff * route.stepM * (i - last)) {
        known[last] = known[i] = false;
        found = true;
        last = -1;
      } else {
        last = i;
      }
    }
  }

  /// The road goes on in a straight line here, whatever the terrain does.
  bool bridged(int i) =>
      ground[i] == Ground.detached ||
      ground[i] == Ground.road && !survey[i].isNaN;

  final heights = Float64List(n);
  var surveyed = 0;
  var before = -1;
  for (var i = 0; i <= n; i++) {
    if (i < n && !known[i]) continue;
    // Fills the gap between the last known point and this one.
    final gap = [for (var k = before + 1; k < i; k++) k];
    final a = before, b = i < n ? i : -1;
    if (a >= 0 && b >= 0 && gap.every(bridged)) {
      for (final k in gap) {
        heights[k] = survey[a] + (survey[b] - survey[a]) * (k - a) / (b - a);
      }
      surveyed += gap.length;
    } else {
      final offA = a < 0 ? null : survey[a] - route.elevation[a];
      final offB = b < 0 ? null : survey[b] - route.elevation[b];
      for (final k in gap) {
        final off = offA != null && offB != null
            ? offA + (offB - offA) * (k - a) / (b - a)
            : offA ?? offB ?? 0;
        heights[k] = route.elevation[k] + off;
      }
    }
    if (i < n) {
      heights[i] = survey[i];
      surveyed++;
    }
    before = i;
  }
  if (surveyed == 0) return route.withElevation(route.elevation, 0);
  final radius = (_smoothingM / route.stepM).round();
  final smooth = RouteProfile.average(
    RouteProfile.average(heights, radius),
    radius,
  );
  return route.withElevation(Float32List.fromList(smooth), surveyed / n);
}
