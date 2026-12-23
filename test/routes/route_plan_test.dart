import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:kellerkind/routes/route_plan.dart';

import 'steady_scene_test.dart' show windingRoute;

void main() {
  test('places beside the road and back', () {
    final plan = RoutePlan.of(windingRoute());
    for (var at = 200.0; at < 3800; at += 37) {
      for (final lateral in [-15.0, -4.0, 0.0, 9.0, 20.0]) {
        final (back, beside) = plan.besideAt(plan.placeAt(at, lateral), at + 5);
        expect(back, closeTo(at, 0.3));
        expect(beside, closeTo(lateral, 0.05));
      }
    }
  });

  test('is about as long as the route and goes on beyond its ends', () {
    final route = windingRoute(), plan = RoutePlan.of(route);
    var length = 0.0;
    var (n, e) = plan.roadAt(0);
    for (var at = 5.0; at <= route.lengthM; at += 5) {
      final (n1, e1) = plan.roadAt(at);
      length += math.sqrt(math.pow(n1 - n, 2) + math.pow(e1 - e, 2));
      (n, e) = (n1, e1);
    }
    expect(length, closeTo(route.lengthM, route.lengthM * 0.05));
    final (n2, e2) = plan.roadAt(route.lengthM + 30);
    expect(
      math.sqrt(math.pow(n2 - n, 2) + math.pow(e2 - e, 2)),
      closeTo(30, 5),
    );
  });
}
