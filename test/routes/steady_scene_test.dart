import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kellerkind/routes/route_profile.dart';
import 'package:kellerkind/ui/routes/route_scene.dart';

/// Bends all the time, up to a radius of about 40 m, and hills.
RouteProfile windingRoute() {
  final distance = <double>[], altitude = <double>[], track = <List<double>>[];
  var lat = 47.6, lng = 11.3, heading = 0.0;
  for (var d = 0.0; d <= 4000; d += 5) {
    distance.add(d);
    altitude.add(600 + 12 * math.sin(d / 160));
    track.add([lat, lng]);
    heading += 5 * 0.026 * math.sin(d / 38);
    lat += 5 * math.cos(heading) / 111320;
    lng += 5 * math.sin(heading) / 75000;
  }
  return RouteProfile.fromStreams(
    id: 'winding',
    name: 'Serpentinen',
    distance: distance,
    altitude: altitude,
    track: track,
  );
}

void main() {
  test('things beside the road glide through the picture', () {
    // Riding at a steady 9 m/s, a tree may move fast, but its speed in the
    // picture must not jump from one frame to the next.
    const size = Size(1920, 1080), step = 0.3;
    final scenery = RouteScenery(windingRoute());
    for (final camera in RouteCamera.values) {
      var worst = 0.0, worstAt = '';
      for (final tree in [1000.0, 1207.0, 1411.0, 1633.0]) {
        final seen = <Offset>[];
        for (var ahead = 325.0; ahead > 60; ahead -= step) {
          final painter = RouteScenePainter(
            scenery,
            ValueNotifier(tree - ahead),
            camera: camera,
          )..paint(Canvas(ui.PictureRecorder()), size);
          seen.add(painter.placeOf(tree, 8));
          final n = seen.length;
          if (n < 3) continue;
          final jerk = (seen[n - 1] - seen[n - 2] * 2 + seen[n - 3]).distance;
          if (jerk > worst) {
            worst = jerk;
            worstAt = '$tree from ${ahead.round()} m, ${camera.name}';
          }
        }
      }
      expect(worst, lessThan(2), reason: worstAt);
    }
  });

  test('things keep their real place, also in bends', () {
    // Seen from two places on the road, a tree has to be where the two lines
    // of sight cross. Painted beside the road in any other way, it would
    // slide past the houses and the ground around it.
    const size = Size(1920, 1080), focal = 1080 * 0.95;
    final scenery = RouteScenery(windingRoute());
    var checked = 0;
    for (var tree = 1000.0; tree < 1500; tree += 23) {
      for (final lateral in [-25.0, -8.0, 8.0, 25.0]) {
        // Where the eyes are, and the direction to the tree.
        final sights = [
          for (final ahead in [70.0, 40.0])
            () {
              final d = tree - ahead;
              final painter = RouteScenePainter(scenery, ValueNotifier(d))
                ..paint(Canvas(ui.PictureRecorder()), size);
              final x = painter.placeOf(tree, lateral).dx;
              final angle =
                  scenery.headingAt(d + 6) + math.atan((x - 960) / focal);
              return (scenery.plan.roadAt(d), angle, x);
            }(),
        ];
        // Not cut off at the side, and seen from clearly different sides.
        final [(a, angleA, xA), (b, angleB, xB)] = sights;
        if (xA < 0 || xA > 1920 || xB < 0 || xB > 1920) continue;
        final cross = math.sin(angleB - angleA);
        if (cross.abs() < 0.08) continue;
        final n = b.$1 - a.$1, e = b.$2 - a.$2;
        final far = (n * math.sin(angleB) - e * math.cos(angleB)) / cross;
        final (north, east) = scenery.plan.placeAt(tree, lateral);
        expect(a.$1 + far * math.cos(angleA), closeTo(north, 0.1));
        expect(a.$2 + far * math.sin(angleA), closeTo(east, 0.1));
        checked++;
      }
    }
    expect(checked, greaterThan(20));
  });
}
