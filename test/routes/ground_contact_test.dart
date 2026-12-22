import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kellerkind/routes/environment/route_environment.dart';
import 'package:kellerkind/routes/route_plan.dart';
import 'package:kellerkind/routes/route_profile.dart';
import 'package:kellerkind/ui/routes/route_scene.dart';

import 'steady_scene_test.dart' show windingRoute;

typedef Place = (double, double, double);

/// Hills with the road following them, houses, a parallel path and side roads.
RouteEnvironment hillyTown(RouteProfile route) {
  const n = EnvironmentSection.pointsPerSection;
  const strips = EnvironmentSection.strips;
  final out = RouteEnvironment(route);
  final plan = RoutePlan.of(route);
  double height((double, double) p) =>
      14 * math.sin(p.$1 / 130) + 11 * math.cos(p.$2 / 90);
  // As from the map, everything belongs to the closest part of the road.
  final road = [
    for (var at = 0.0; at < route.lengthM; at += 5) plan.roadAt(at),
  ];
  bool own(double at, double lateral) {
    final (n, e) = plan.placeAt(at, lateral);
    return road.every((p) {
      final dn = p.$1 - n, de = p.$2 - e;
      return math.sqrt(dn * dn + de * de) > lateral.abs() - 0.5;
    });
  }

  for (var index = 0; index < out.sectionCount; index++) {
    final points = math.min(n, route.elevation.length - index * n);
    final rise = List<double>.filled(points * 2 * strips.length, 0);
    for (var p = 0; p < points; p++) {
      for (final side in const [-1, 1]) {
        for (final (k, far) in strips.indexed) {
          rise[EnvironmentSection.slot(p, side, k)] =
              height(plan.placeAt((index * n + p) * route.stepM, side * far)) -
              height(plan.roadAt((index * n + p) * route.stepM));
        }
      }
    }
    final start = index * n * route.stepM, length = points * route.stepM;
    out.add([
      EnvironmentSection(
        index: index,
        points: points,
        land: Uint8List(rise.length)
          ..fillRange(0, rise.length, Land.settlement.index),
        rise: Float32List.fromList(rise),
        overWater: Uint8List(points),
        roadHalf: Uint8List(points)..fillRange(0, points, 30),
        lines: [
          for (var at = start + 30; at < start + length - 30; at += 120)
            if (own(at, -80) && own(at, 80))
              EnvironmentLine(
                LineKind.road,
                Float32List.fromList([at, at]),
                Float32List.fromList([-80, 80]),
              ),
          EnvironmentLine(
            LineKind.path,
            Float32List.fromList([
              for (var at = start; at < start + length; at += 10) at,
            ]),
            Float32List.fromList([
              for (var at = start; at < start + length; at += 10) 9,
            ]),
          ),
        ],
        buildings: [
          for (var at = start + 60; at < start + length - 60; at += 60)
            for (final lateral in const [-28.0, -13.0, 15.0, 45.0])
              if (own(at, lateral * 1.3))
                EnvironmentBuilding(
                  at: at,
                  lateral: lateral,
                  halfLength: 9,
                  halfWidth: 5,
                  height: 9,
                  angle: lateral / 100,
                ),
        ],
        nearSkyline: Float32List(EnvironmentSection.skylineDirections),
        farSkyline: Float32List(EnvironmentSection.skylineDirections),
      ),
    ]);
  }
  return out;
}

/// Height of a painted face at a place, or null beside it.
double? heightOn(List<Place> face, double x, double z) {
  for (var i = 1; i < face.length - 1; i++) {
    final (ax, az, ah) = face[0];
    final (bx, bz, bh) = face[i];
    final (cx, cz, ch) = face[i + 1];
    final area = (bx - ax) * (cz - az) - (cx - ax) * (bz - az);
    if (area.abs() < 1e-6) continue;
    final u = ((x - ax) * (cz - az) - (cx - ax) * (z - az)) / area;
    final v = ((bx - ax) * (z - az) - (x - ax) * (bz - az)) / area;
    if (u < -1e-6 || v < -1e-6 || u + v > 1 + 1e-6) continue;
    return ah + (bh - ah) * u + (ch - ah) * v;
  }
  return null;
}

void main() {
  // A wall that goes on below the ground looks right in a still picture. But
  // its lower edge then moves slower than the ground next to it, as if the
  // ground slipped away under the house. So whatever touches the ground has to
  // be exactly on the surface that is painted, near and far.
  final straight = RouteProfile.fromStreams(
    id: 'straight',
    name: 'Gerade',
    distance: [for (var d = 0.0; d <= 3000; d += 10) d],
    altitude: [
      for (var d = 0.0; d <= 3000; d += 10) 200 + 9 * math.sin(d / 90),
    ],
    track: [
      for (var d = 0.0; d <= 3000; d += 10) [47.6 + d / 111320, 11.3],
    ],
  );
  const size = Size(1920, 1080), focal = 1080 * 0.95;

  for (final (name, route) in [
    ('straight', straight),
    ('bends', windingRoute()),
  ]) {
    for (final known in [true, false]) {
      test('$name, ${known ? 'real' : 'invented'} land: nothing slides', () {
        final scenery = RouteScenery(route, known ? hillyTown(route) : null);
        final off = <String, List<double>>{};
        for (final theme in RouteTheme.values) {
          for (final camera in RouteCamera.values) {
            for (var d = 700.0; d < 1500; d += 53.7) {
              final painter = RouteScenePainter(
                scenery,
                ValueNotifier(d),
                theme: theme,
                camera: camera,
              )..painted = PaintedFaces();
              painter.paint(Canvas(ui.PictureRecorder()), size);
              final seen = painter.painted!;
              void check(String what, Iterable<Place> places) {
                for (final (x, z, h) in places) {
                  if (z < 3 || x.abs() > z) continue;
                  final gaps = [
                    for (final face in seen.ground)
                      if (heightOn(face, x, z) case final g?)
                        (g - h).abs() * focal / z,
                  ];
                  if (gaps.isEmpty) continue;
                  (off['$what ${theme.name}'] ??= []).add(
                    gaps.reduce(math.min),
                  );
                }
              }

              check('walls', seen.walls.expand((w) => w));
              check('feet', seen.feet);
              check('lines', seen.lines.expand((l) => l));
              check('patches', seen.patches.expand((p) => p));
            }
          }
        }
        for (final MapEntry(key: what, value: gaps) in off.entries) {
          gaps.sort();
          // Half a metre too low would be 25 px at 20 m.
          expect(gaps[(gaps.length * 0.99).floor()], lessThan(3), reason: what);
          expect(gaps.last, lessThan(12), reason: what);
        }
        expect(off.keys, contains('walls belleville'));
        expect(off.keys, contains('feet clear'));
        expect(off.keys, contains('patches belleville'));
      });
    }
  }
}
