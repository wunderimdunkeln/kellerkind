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
}
