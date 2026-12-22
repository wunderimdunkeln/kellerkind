import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kellerkind/routes/route_cues.dart';
import 'package:kellerkind/routes/route_profile.dart';
import 'package:kellerkind/routes/route_store.dart';
import 'package:kellerkind/routes/strava_routes.dart';

import 'route_fixtures.dart';

void main() {
  test('keeps length, grades and the bend of the track', () {
    final r = hillRoute();
    expect(r.lengthM, closeTo(10000, 0.01));
    expect(r.gradeAt(1000), closeTo(0, 0.1));
    expect(r.gradeAt(3500), closeTo(6, 0.1));
    expect(r.gradeAt(6000), closeTo(-5, 0.1));
    expect(r.gainM, closeTo(180, 4));
    var turned = 0.0;
    for (var d = 900.0; d < 1400; d++) {
      turned += r.bendAt(d);
    }
    expect(turned, closeTo(90, 8));
  });

  test('GPS noise does not turn into walls', () {
    final r = hillRoute(noise: 1.5);
    expect(r.steepest, lessThan(9));
    expect(r.gainM, closeTo(180, 40));
    expect(r.climbs, hasLength(1));
  });

  test('finds the climb', () {
    final c = hillRoute().climbs.single;
    expect(c.startM, closeTo(2000, 150));
    expect(c.endM, closeTo(5000, 150));
    expect(c.grade, closeTo(6, 0.3));
  });

  test('a long route stays small and survives the round trip', () {
    final distance = [for (var i = 0; i <= 25000; i++) i * 10.0];
    final r = RouteProfile.fromStreams(
      id: 'r9',
      name: 'Lang',
      distance: distance,
      altitude: [for (final d in distance) 500 + (d % 20000) / 40],
    );
    final text = jsonEncode(r.toJson());
    expect(text.length, lessThan(17000));
    final back = RouteProfile.fromJson(
      jsonDecode(text) as Map<String, dynamic>,
    );
    expect(back.lengthM, closeTo(250000, 0.01));
    expect(back.bends, r.bends);
    for (var d = 0.0; d < 250000; d += 777) {
      expect(back.elevationAt(d), closeTo(r.elevationAt(d), 0.06));
    }
  });

  test('missing elevation and tiny routes are refused', () {
    expect(
      () => RouteProfile.fromStreams(
        id: 'a',
        name: '',
        distance: [0, 1000],
        altitude: [],
      ),
      throwsA(isA<RouteDataException>()),
    );
    expect(
      () => RouteProfile.fromStreams(
        id: 'a',
        name: '',
        distance: [0, 100],
        altitude: [1, 2],
      ),
      throwsA(isA<RouteDataException>()),
    );
  });

  test('standing still in the recording does no harm', () {
    final r = RouteProfile.fromStreams(
      id: 'a',
      name: '',
      distance: [0, 0, 500, 500, 500, 1000, 1000],
      altitude: [100, 100, 100, 101, 100, 100, 100],
    );
    expect(r.elevation.every((e) => e.isFinite), isTrue);
    expect(r.steepest, lessThan(3));
  });

  test('hints: start, before, on and at the top of the climb, end', () {
    final r = hillRoute();
    expect(routeCueAt(r, 50), contains('ein Anstieg'));
    expect(routeCueAt(r, 1000), isNull);
    expect(routeCueAt(r, r.climbs.single.startM - 100), contains('bergauf'));
    expect(routeCueAt(r, r.climbs.single.startM + 20), contains('Ruhig'));
    expect(routeCueAt(r, r.climbs.single.endM - 50), contains('Gleich oben'));
    expect(routeCueAt(r, 9050), contains('Letzter Kilometer'));
  });

  test('grades and distances read well', () {
    expect(formatGrade(6.44), '6,4 %');
    expect(formatGrade(-0.04), '0,0 %');
    expect(formatGrade(-3.25), startsWith('−3,'));
    expect(formatDistance(849), '850 m');
    expect(formatDistance(12340), '12,3 km');
  });

  group('RouteStore', () {
    late Directory tmp;
    var now = DateTime(2026, 12, 22);
    const summary = RouteSummary(
      kind: RouteKind.activity,
      stravaId: '1',
      name: 'Hausrunde',
      distanceM: 10000,
      gainM: 180,
    );
    setUp(() async => tmp = await Directory.systemTemp.createTemp('kk_routes'));
    tearDown(() => tmp.delete(recursive: true));

    test('keeps a route for seven days, then deletes it', () async {
      final store = RouteStore(tmp, clock: () => now);
      await store.save(summary, hillRoute());
      now = now.add(const Duration(days: 6));
      expect((await store.find('a1'))!.summary.name, 'Hausrunde');
      expect(await store.load(), hasLength(1));
      now = now.add(const Duration(days: 1));
      expect(await store.find('a1'), isNull);
      expect(await store.load(), isEmpty);
      expect(tmp.listSync(), isEmpty);
    });

    test('old files without a track are loaded again', () async {
      final store = RouteStore(tmp, clock: () => now);
      await store.save(summary, hillRoute());
      final f = File('${tmp.path}/a1.json');
      final j = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
      f.writeAsStringSync(jsonEncode(j..remove('version')));
      expect(await store.find('a1'), isNull);
    });

    test('the environment goes with its route', () async {
      final store = RouteStore(tmp, clock: () => now);
      await store.save(summary, hillRoute());
      await store.addEnvironment('a1', 'x');
      await store.addEnvironment('a99', 'not stored');
      await store.load();
      expect(await store.readEnvironment('a1'), contains('x'));
      expect(await store.readEnvironment('a99'), isEmpty);
      now = now.add(const Duration(days: 7));
      expect(await store.load(), isEmpty);
      expect(tmp.listSync(), isEmpty);
    });

    test('broken files and clear()', () async {
      final store = RouteStore(tmp, clock: () => now);
      File('${tmp.path}/a7.json').writeAsStringSync('{x');
      await store.save(summary, hillRoute());
      expect(await store.load(), hasLength(1));
      await store.clear();
      expect(tmp.listSync(), isEmpty);
    });
  });
}
