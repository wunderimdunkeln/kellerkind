import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kellerkind/routes/environment/environment_loader.dart';
import 'package:kellerkind/routes/road_matcher.dart';
import 'package:kellerkind/routes/route_aligner.dart';
import 'package:kellerkind/routes/route_profile.dart';
import 'package:kellerkind/routes/route_store.dart';
import 'package:kellerkind/routes/strava_routes.dart';

import 'route_fixtures.dart';
import 'tile_fixtures.dart';

/// A track through places given in metres east and north.
RouteTrack _track(List<(double, double)> places) {
  final at = [for (final (e, n) in places) spot(e, n)];
  return RouteTrack(
    Float64List.fromList([for (final p in at) p.$1]),
    Float64List.fromList([for (final p in at) p.$2]),
  );
}

/// Metres east and north, the other way round.
List<(double, double)> _places(RouteTrack t) => [
  for (var i = 0; i < t.length; i++)
    (
      (t.lng[i] - 11) * 111320 * math.cos(48 * math.pi / 180),
      (t.lat[i] - 48) * 111320,
    ),
];

MapFeature _road(String kind, List<(double, double)> places) => mapLine(
  'transportation',
  {'class': kind},
  [for (final (e, n) in places) spot(e, n)],
);

({List<(double, double)> places, double onRoads}) _match(
  List<(double, double)> places,
  List<MapFeature> map,
) {
  final track = _track(places);
  final r = matchToRoads(track, {
    for (final id in tilesForMatching(track)) id: writeTile(id, map),
  });
  return (places: _places(r.track), onRoads: r.onRoads);
}

void main() {
  // Every 20 m to the north, swaying up to 8 m to both sides.
  final swaying = [
    for (var i = 0; i < 40; i++) (8 * math.sin(i / 3), 100 + i * 20.0),
  ];

  test('a swaying track comes to lie on the road', () {
    final r = _match(swaying, [
      _road('minor', [(0, 0), (0, 1000)]),
    ]);
    expect(r.onRoads, 1);
    for (final (i, (e, n)) in r.places.indexed) {
      expect(e, closeTo(0, 0.5));
      expect(n, closeTo(swaying[i].$2, 3));
    }
  });

  test('corners follow the road, side streets are passed', () {
    final r = _match(
      [
        for (var i = 0; i < 20; i++) (5.0, 100 + i * 20.0),
        for (var i = 1; i < 20; i++) (i * 20.0, 493.0),
      ],
      [
        // The corner lies between two nodes, as the map leaves out points.
        _road('minor', [(0, 0), (0, 900)]),
        _road('minor', [(0, 500), (600, 500)]),
        _road('minor', [(-100, 300), (100, 300)]),
      ],
    );
    expect(r.onRoads, 1);
    for (final (e, n) in r.places) {
      expect(math.min(e.abs(), (n - 500).abs()), lessThan(0.6));
      expect(e, greaterThan(-0.6));
      expect(n, lessThan(500.6));
    }
  });

  test('the road counts, not the path closer to the track', () {
    final r = _match(
      [for (var i = 0; i < 40; i++) (4.5, 100 + i * 20.0)],
      [
        _road('secondary', [(0, 0), (0, 1000)]),
        _road('path', [(8, 0), (8, 1000)]),
      ],
    );
    for (final (e, _) in r.places) {
      expect(e, closeTo(0, 0.5));
    }
  });

  test('no jump to a parallel road for a few bad points', () {
    final r = _match(
      [
        for (var i = 0; i < 40; i++)
          (i >= 18 && i < 22 ? 17.0 : 2.0, 100 + i * 20.0),
      ],
      [
        _road('minor', [(0, 0), (0, 1000)]),
        _road('minor', [(20, 0), (20, 1000)]),
      ],
    );
    for (final (e, _) in r.places) {
      expect(e, closeTo(0, 0.5));
    }
  });

  test('out and back on the same road', () {
    final r = _match(
      [
        for (var i = 0; i <= 20; i++) (6.0, 100 + i * 20.0),
        for (var i = 19; i >= 0; i--) (-6.0, 100 + i * 20.0),
      ],
      [
        _road('minor', [(0, 0), (0, 1000)]),
      ],
    );
    expect(r.onRoads, 1);
    expect(r.places.last.$2, closeTo(100, 5));
    expect(r.places[20].$2, greaterThan(470));
  });

  test('without a road the recording stays, joined without a step', () {
    final r = _match(
      [for (var i = 0; i < 60; i++) (10.0, 100 + i * 20.0)],
      [
        _road('minor', [(0, 0), (0, 500)]),
        // Nobody rides here.
        _road('motorway', [(5, 500), (5, 1400)]),
      ],
    );
    expect(r.onRoads, inExclusiveRange(0.2, 0.6));
    expect(r.places.first.$1, closeTo(0, 0.5));
    expect(r.places.last.$1, closeTo(10, 0.01));
    for (var i = 1; i < r.places.length; i++) {
      expect((r.places[i].$1 - r.places[i - 1].$1).abs(), lessThan(4));
    }
    final none = _match(swaying, const []);
    expect(none.onRoads, 0);
    for (final (i, (e, _)) in none.places.indexed) {
      expect(e, closeTo(swaying[i].$1, 0.01));
    }
  });

  group('loading', () {
    var online = true;
    var asked = 0;
    EnvironmentSource source() => EnvironmentSource(
      client: MockClient((r) async {
        asked++;
        if (!online) throw const SocketException('offline');
        final p = r.url.pathSegments;
        final id = (
          z: int.parse(p[p.length - 3]),
          x: int.parse(p[p.length - 2]),
          y: int.parse(p.last.split('.').first),
        );
        return http.Response.bytes(
          writeTile(id, [
            _road('minor', [(4, -50), (4, 1000)]),
          ]),
          200,
        );
      }),
    );
    setUp(() {
      online = true;
      asked = 0;
    });

    test('keeps elevation and length, loads each tile once', () async {
      final route = hillRoute();
      final s = source();
      final r = (await alignToRoads(route, s))!;
      expect(r.elevation, route.elevation);
      expect(r.lengthM, route.lengthM);
      expect(r.roadShare, inExclusiveRange(0.05, 0.2));
      expect(_places(r.track!)[10].$1, closeTo(4, 0.5));
      expect(RouteProfile.fromJson(r.toJson()).roadShare, r.roadShare);
      final before = asked;
      await alignToRoads(route, s);
      expect(asked, before);
    });

    test('offline or too slow: no result', () async {
      online = false;
      expect(await alignToRoads(hillRoute(), source()), isNull);
      online = true;
      expect(
        await alignToRoads(hillRoute(), source(), patience: Duration.zero),
        isNull,
      );
    });
  });

  test('storing the aligned route keeps its age, not its scenery', () async {
    final tmp = await Directory.systemTemp.createTemp('kk_align');
    addTearDown(() => tmp.delete(recursive: true));
    var now = DateTime(2026, 12, 1);
    final store = RouteStore(tmp, clock: () => now);
    const summary = RouteSummary(
      kind: RouteKind.activity,
      stravaId: '1',
      name: 'Hausrunde',
      distanceM: 10000,
      gainM: 180,
    );
    final route = hillRoute();
    await store.save(summary, route);
    await store.addEnvironment('a1', 'old');
    final loaded = (await store.find('a1'))!;
    now = now.add(const Duration(days: 6));
    await store.save(
      summary,
      route.onRoads(route.track!, 1),
      loadedAt: loaded.loadedAt,
    );
    expect(await store.readEnvironment('a1'), isEmpty);
    expect((await store.find('a1'))!.profile.roadShare, 1);
    now = now.add(const Duration(days: 1));
    expect(await store.find('a1'), isNull);
  });
}
