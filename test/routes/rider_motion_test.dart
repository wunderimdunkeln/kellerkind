import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kellerkind/ui/routes/rider/rider_motion.dart';
import 'package:kellerkind/ui/routes/route_scene.dart';

import 'route_fixtures.dart';

void main() {
  const dt = 1 / 30;

  /// Rides for [seconds] and returns how often the crank turned.
  double ride(
    RiderMotion m,
    double seconds, {
    bool riding = true,
    int? power = 180,
    double? cadence = 90,
    double speed = 9,
    double grade = 0,
    double curvature = 0,
    void Function()? each,
  }) {
    var turned = 0.0;
    for (var i = 0; i < seconds * 30; i++) {
      final before = m.crank;
      m.advance(
        dt,
        riding: riding,
        speed: speed,
        grade: grade,
        curvature: curvature,
        ftp: 250,
        power: power,
        cadence: cadence,
      );
      turned += (m.crank - before) % (2 * math.pi) / (2 * math.pi);
      each?.call();
    }
    return turned;
  }

  test('the legs turn as fast as the rider pedals', () {
    final m = RiderMotion();
    ride(m, 3);
    expect(ride(m, 20), closeTo(30, 0.1));
    ride(m, 3, cadence: 60);
    expect(ride(m, 20, cadence: 60), closeTo(20, 0.1));
  });

  test('without a cadence sensor the legs follow the power', () {
    final m = RiderMotion();
    ride(m, 3, cadence: null);
    expect(ride(m, 6, cadence: null), closeTo(8, 0.1));
    ride(m, 4, cadence: null, power: 0);
    expect(ride(m, 5, cadence: null, power: 0), closeTo(0, 0.01));
  });

  test('leans into bends, more at higher speed', () {
    final m = RiderMotion();
    ride(m, 4, curvature: 0.02, speed: 6);
    final slow = m.lean;
    ride(m, 4, curvature: 0.02, speed: 11);
    expect(slow, greaterThan(0.05));
    expect(m.lean, greaterThan(slow));
    expect(m.eyeRoll, greaterThan(0));
    ride(m, 4, curvature: -0.2, speed: 15);
    expect(m.lean, closeTo(-RiderMotion.maxLean, 0.01));
  });

  test('coasting through a bend the outer pedal is down', () {
    for (final side in const [-1, 1]) {
      final m = RiderMotion();
      ride(m, 3);
      ride(m, 6, cadence: 0, power: 0, curvature: side * 0.03);
      // 0 is the right pedal on top, for a bend to the right.
      expect(math.cos(m.crank) * side, closeTo(1, 0.02));
    }
  });

  test('stands up for heavy gears and sprints, then sits down again', () {
    final m = RiderMotion();
    ride(m, 10);
    expect(m.standing, lessThan(0.01));
    ride(m, 4, power: 280, cadence: 55, grade: 9, speed: 4);
    expect(m.standing, greaterThan(0.95));
    ride(m, 12);
    expect(m.standing, lessThan(0.01));
    ride(m, 3, power: 450, cadence: 110);
    expect(m.standing, greaterThan(0.95));
  });

  test('loosens up out of the saddle on long climbs only', () {
    final m = RiderMotion();
    var highest = 0.0;
    void watch() => highest = math.max(highest, m.standing);
    ride(m, 60, power: 220, cadence: 80, grade: 2, each: watch);
    expect(highest, lessThan(0.01));
    ride(m, 60, power: 220, cadence: 80, grade: 7, speed: 4, each: watch);
    expect(highest, greaterThan(0.95));
  });

  test('stops with a foot down and then keeps still', () {
    final m = RiderMotion();
    expect(m.settled, isTrue);
    ride(m, 5, curvature: 0.02);
    expect(m.settled, isFalse);
    expect(m.stopped, lessThan(0.01));
    // The trainer still reports the last values.
    ride(m, 4, riding: false, speed: 0);
    expect(m.stopped, greaterThan(0.99));
    expect(m.settled, isTrue);
  });

  test('the eyes move with every pedal stroke, but gently', () {
    final m = RiderMotion();
    ride(m, 3);
    final side = <double>[], up = <double>[];
    ride(
      m,
      2,
      each: () {
        side.add(m.eyeSide);
        up.add(m.eyeUp);
      },
    );
    double range(List<double> v) => v.reduce(math.max) - v.reduce(math.min);
    expect(range(side), inInclusiveRange(0.05, 0.2));
    expect(range(up), inInclusiveRange(0.02, 0.1));
  });

  testWidgets('draws the figure in every pose', (tester) async {
    final scenery = RouteScenery(hillRoute());
    final poses = {
      'stopped': RiderMotion(),
      'riding': RiderMotion.riding(),
      'right': RiderMotion.riding(lean: 0.6),
      'left': RiderMotion.riding(lean: -0.6, glance: -1),
      'standing': RiderMotion.riding(standing: 1, crank: 4.7),
      'tuck': RiderMotion.riding(tuck: 1),
    };
    for (final theme in RouteTheme.values) {
      for (final MapEntry(key: name, value: motion) in poses.entries) {
        for (final camera in RouteCamera.values) {
          await tester.pumpWidget(
            CustomPaint(
              painter: RouteScenePainter(
                scenery,
                ValueNotifier(3000),
                theme: theme,
                camera: camera,
                motion: motion,
              ),
              size: Size.infinite,
            ),
          );
          expect(
            tester.takeException(),
            isNull,
            reason: '$name, ${theme.name}, ${camera.name}',
          );
        }
      }
    }
  });
}
