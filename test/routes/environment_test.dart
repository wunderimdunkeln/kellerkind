import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kellerkind/routes/environment/elevation_grid.dart';
import 'package:kellerkind/routes/environment/environment_builder.dart';
import 'package:kellerkind/routes/environment/environment_loader.dart';
import 'package:kellerkind/routes/environment/route_environment.dart';
import 'package:kellerkind/routes/environment/vector_tile.dart';
import 'package:kellerkind/routes/route_profile.dart';
import 'package:kellerkind/routes/route_store.dart';
import 'package:kellerkind/routes/strava_routes.dart';
import 'package:kellerkind/ui/routes/route_scene.dart';
import 'package:kellerkind/ui/routes/route_scenery.dart';
import 'package:material_ui/material_ui.dart';

import 'route_fixtures.dart';
import 'tile_fixtures.dart';

/// The route goes north for a kilometre first. A lake lies to the right, a
/// forest to the left, a road crosses, another one runs beside it.
final _features = [
  mapArea(
    'water',
    {'class': 'lake'},
    [spot(30, 100), spot(400, 100), spot(400, 400), spot(30, 400)],
  ),
  mapArea(
    'landcover',
    {'class': 'wood'},
    [spot(-300, 100), spot(-15, 100), spot(-15, 400), spot(-300, 400)],
  ),
  // The ridden road itself, 3 m off, as maps and GPS never agree.
  mapLine('transportation', {'class': 'minor'}, [spot(3, -100), spot(3, 950)]),
  mapLine(
    'transportation',
    {'class': 'primary'},
    [spot(50, 450), spot(50, 900)],
  ),
  mapLine(
    'transportation',
    {'class': 'tertiary'},
    [spot(-150, 600), spot(150, 600)],
  ),
  mapLine(
    'transportation',
    {'class': 'rail', 'brunnel': 'tunnel'},
    [spot(-150, 700), spot(150, 700)],
  ),
  mapArea(
    'building',
    {'render_height': 8},
    [spot(15, 500), spot(25, 500), spot(25, 520), spot(15, 520)],
  ),
  // On the road because of an inexact track: moved aside.
  mapArea(
    'building',
    {'render_height': 8},
    [spot(-12, 800), spot(-3, 800), spot(-3, 812), spot(-12, 812)],
  ),
];

/// Rises to the west, and a mountain range far in the north.
double _height(double lat, double lng) =>
    500 + math.max(0, (11 - lng) * 1000) + (lat > 48.1 ? 1500 : 0);

ElevationGrid _grid(int zoom, Set<TileId> ids) => ElevationGrid(zoom, {
  for (final id in ids)
    id: Float32List.fromList([
      for (var y = 0; y < 256; y++)
        for (var x = 0; x < 256; x++)
          () {
            final p = tileLatLng(
              id.x + (x + 0.5) / 256,
              id.y + (y + 0.5) / 256,
              zoom,
            );
            return _height(p.lat, p.lng);
          }(),
    ]),
});

/// A street of closed rows for 300 m, and a single house further on.
final _street = [
  // The lamps of the drawn theme stand where people live.
  mapArea(
    'landuse',
    {'class': 'residential'},
    [spot(-200, 250), spot(200, 250), spot(200, 700), spot(-200, 700)],
  ),
  for (var y = 300.0; y < 600; y += 20)
    for (final x in const [-20.0, 10.0])
      mapArea(
        'building',
        {'render_height': 15},
        [spot(x, y), spot(x + 12, y), spot(x + 12, y + 19), spot(x, y + 19)],
      ),
  mapArea(
    'building',
    {'render_height': 6},
    [spot(12, 930), spot(22, 930), spot(22, 942), spot(12, 942)],
  ),
];

EnvironmentSection _section(
  RouteProfile route, {
  int index = 0,
  List<MapFeature>? features,
}) {
  final need = tilesForSection(route.track!, index);
  return buildSection(
    track: route.track!,
    stepM: route.stepM,
    index: index,
    map: {for (final id in need.map) id: writeTile(id, features ?? _features)},
    ground: _grid(groundZoom, need.ground),
    nearHills: _grid(nearHillZoom, need.near),
    farHills: _grid(farHillZoom, need.far),
  );
}

final _inCity = isA<EnvironmentBuilding>().having((b) => b.city, 'city', true);

void main() {
  final route = hillRoute();
  late final section = _section(route);
  Land land(EnvironmentSection s, double at, int side, int strip) =>
      Land.values[s.land[EnvironmentSection.slot(
        (at / route.stepM).round(),
        side,
        strip,
      )]];

  test('vector tiles: tags, lines and areas', () {
    const id = (z: 14, x: 8692, y: 5690);
    final p = tileLatLng(id.x + 0.25, id.y + 0.5, 14);
    final q = tileLatLng(id.x + 0.75, id.y + 0.5, 14);
    final bytes = writeTile(id, [
      mapLine(
        'transportation',
        {'class': 'track', 'ramp': 1},
        [(p.lat, p.lng), (q.lat, q.lng)],
      ),
      mapLine('boundary', {}, [(p.lat, p.lng), (q.lat, q.lng)]),
    ]);
    final layers = readVectorTile(bytes, layers: {'transportation'});
    expect(layers.keys, ['transportation']);
    final f = layers.values.single.single;
    expect(f.type, TileGeometry.line);
    expect(f.tags, {'class': 'track', 'ramp': 1});
    expect(f.parts.single, [0.25, 0.5, 0.75, 0.5]);
    expect(
      () => readVectorTile(
        Uint8List.sublistView(bytes, 0, 40),
        layers: {'transportation'},
      ),
      throwsFormatException,
    );
  });

  test('tile numbers', () {
    // Munich, checked with the OpenStreetMap wiki's formula.
    final p = tilePosition(48.1374, 11.5755, 14);
    expect((p.x.floor(), p.y.floor()), (8718, 5685));
    final back = tileLatLng(p.x, p.y, 14);
    expect(back.lat, closeTo(48.1374, 1e-9));
    expect(back.lng, closeTo(11.5755, 1e-9));
  });

  test('land on both sides of the road', () {
    expect(land(section, 240, 1, 0), Land.meadow);
    expect(land(section, 240, 1, 3), Land.water);
    expect(land(section, 240, -1, 3), Land.forest);
    expect(land(section, 600, -1, 3), Land.meadow);
    // The ground rises to the west (left).
    final left = section.rise[EnvironmentSection.slot(30, -1, 7)];
    expect(left, closeTo(500 / 74490 * 1000, 0.8));
    expect(section.rise[EnvironmentSection.slot(30, 1, 7)], closeTo(0, 0.1));
  });

  test('roads: crossing and beside, without the ridden one', () {
    final inside = section.lines.where((l) => l.from < 1000).toList();
    final kinds = inside.map((l) => l.kind).toList();
    expect(kinds, unorderedEquals([LineKind.mainRoad, LineKind.road]));
    final beside = inside.firstWhere((l) => l.kind == LineKind.mainRoad);
    expect(beside.lateral.first, closeTo(50, 1));
    expect(beside.at.first, closeTo(450, 1));
    final crossing = inside.firstWhere((l) => l.kind == LineKind.road);
    expect(crossing.at, everyElement(closeTo(600, 1)));
    expect(crossing.lateral.first, closeTo(-150, 2));
    expect(crossing.lateral.last, closeTo(150, 2));
  });

  test('the road is as wide as the real one', () {
    double half(List<MapFeature> features, double at) {
      final made = _section(route, features: features);
      final back = EnvironmentSection.decode(
        made.encode(route.stepM),
        route.stepM,
      )!;
      return back.roadHalf[(at / route.stepM).round()] / 10;
    }

    MapFeature road(String kind, double x, double from, double to) => mapLine(
      'transportation',
      {'class': kind},
      [spot(x, from), spot(x, to)],
    );
    // A main road that becomes a lane; a cycle path runs beside it, closer
    // to the track, and a motorway crosses.
    final features = [
      road('primary', 5, -100, 500),
      road('path', 1, -100, 500),
      road('service', 2, 500, 950),
      mapLine(
        'transportation',
        {'class': 'motorway'},
        [spot(-150, 300), spot(150, 300)],
      ),
    ];
    expect(half(features, 200), 3.7);
    expect(half(features, 300), 3.7);
    expect(half(features, 800), 1.9);
    // No step where one becomes the other.
    final made = _section(route, features: features).roadHalf;
    for (var i = 1; i < 90; i++) {
      expect((made[i] - made[i - 1]).abs(), lessThan(6));
    }
    // Unknown to the map.
    expect(half(const [], 400), EnvironmentSection.usualRoadHalf);

    final scenery = RouteScenery(
      route,
      RouteEnvironment(route)..add([_section(route, features: features)]),
    );
    expect(scenery.roadHalfAt(200), closeTo(3.7, 0.001));
    expect(scenery.roadHalfAt(800), closeTo(1.9, 0.001));
    expect(RouteScenery(route).roadHalfAt(200), 3);
  });

  test('buildings stand beside the road, not on it', () {
    final [a, b] = section.buildings;
    expect(a.at, closeTo(510, 1));
    expect(a.lateral, closeTo(20, 1));
    expect(a.halfLength, closeTo(10, 0.5));
    expect(a.halfWidth, closeTo(5, 0.5));
    expect(a.angle.abs(), lessThan(0.05));
    expect(a.height, 8);
    expect(b.lateral + b.halfWidth, lessThan(-5));
  });

  test('houses in a city: dense and near its middle', () {
    List<EnvironmentBuilding> near(Map<String, Object> place, double km) {
      final made = _section(
        route,
        features: [..._street, mapPoint('place', place, spot(km * 1000, 450))],
      );
      return EnvironmentSection.decode(
        made.encode(route.stepM),
        route.stepM,
      )!.buildings;
    }

    final city = near({'class': 'city', 'rank': 7}, 2);
    expect(city, hasLength(31));
    expect(city.where((b) => b.at < 610), everyElement(_inCity));
    expect(city.last.at, closeTo(936, 2));
    expect(city.last.city, isFalse);
    // Only large ones reach further out.
    expect(near({'class': 'city', 'rank': 7}, 6).any((b) => b.city), isFalse);
    expect(near({'class': 'city', 'rank': 1}, 6).any((b) => b.city), isTrue);
    expect(near({'class': 'town', 'rank': 11}, 0).any((b) => b.city), isFalse);
  });

  test('mountains stand where they are', () {
    double sky(Float32List s, double degrees) =>
        s[(degrees / 3).round() % EnvironmentSection.skylineDirections];
    // 1500 m higher from 11 km on.
    expect(sky(section.farSkyline, 0), closeTo(1500 / 11130, 0.01));
    expect(sky(section.farSkyline, 180), lessThan(0.001));
    expect(sky(section.nearSkyline, 0), lessThan(0.001));
  });

  test('stored form', () {
    final line = section.encode(route.stepM);
    expect(line, isNot(contains('\n')));
    expect(line.length, lessThan(12000));
    final back = EnvironmentSection.decode(line, route.stepM)!;
    expect(back.index, 0);
    expect(back.land, section.land);
    expect(back.rise[40], closeTo(section.rise[40], 0.051));
    expect(back.lines, hasLength(section.lines.length));
    expect(back.lines.first.at.last, closeTo(section.lines.first.at.last, .3));
    expect(
      back.buildings.last.lateral,
      closeTo(section.buildings.last.lateral, .06),
    );
    expect(back.farSkyline[0], closeTo(section.farSkyline[0], 1e-4));
    expect(EnvironmentSection.decode(line.substring(9), route.stepM), isNull);
    expect(EnvironmentSection.decode('', route.stepM), isNull);
  });

  test('scenery: no trees on roads, water or houses', () {
    final environment = RouteEnvironment(route)..add([section]);
    final scenery = RouteScenery(route, environment);
    final s = scenery.sectionAt(300)!;
    final plants = s.objects.whereType<Plant>().toList();
    expect(plants.length, greaterThan(40));
    for (final p in plants) {
      if (p.at > 590 && p.at < 610) {
        expect((p.at - 600).abs(), greaterThan(LineKind.road.halfWidth));
      }
      if (p.at > 120 && p.at < 380) expect(p.lateral, lessThan(36));
    }
    expect(s.objects.whereType<SceneBuilding>(), hasLength(2));
    expect(scenery.headingAt(300), closeTo(0, 0.02));
    expect(scenery.headingAt(5000), closeTo(math.pi / 2, 0.02));
    expect(scenery.sectionAt(9000), isNull);
  });

  testWidgets('draws known and unknown stretches', (tester) async {
    final city = _section(
      route,
      features: [
        ..._street,
        mapPoint('place', {'class': 'city', 'rank': 1}, spot(0, 0)),
      ],
    );
    for (final (theme, stretch) in [
      for (final theme in RouteTheme.values) ...[
        (theme, section),
        (theme, city),
      ],
    ]) {
      final environment = RouteEnvironment(route)..add([stretch]);
      final scenery = RouteScenery(route, environment);
      for (final at in [
        0.0,
        250.0,
        310.0,
        480.0,
        595.0,
        790.0,
        1950.0,
        9990.0,
      ]) {
        for (final camera in RouteCamera.values) {
          await tester.pumpWidget(
            CustomPaint(
              painter: RouteScenePainter(
                scenery,
                ValueNotifier(at),
                theme: theme,
                camera: camera,
              ),
              size: Size.infinite,
            ),
          );
          expect(
            tester.takeException(),
            isNull,
            reason: '${theme.name}, ${camera.name} at $at m',
          );
        }
      }
    }
  });

  test('every theme has a colour for all land and all lines', () {
    for (final theme in RouteTheme.values) {
      expect(theme.look.land.keys, unorderedEquals(Land.values));
      expect(theme.look.lines.keys, unorderedEquals(LineKind.values));
    }
  });

  group('EnvironmentLoader', () {
    late Directory tmp;
    late RouteStore store;
    late List<Uri> asked;
    var online = true;
    const summary = RouteSummary(
      kind: RouteKind.activity,
      stravaId: '1',
      name: 'Hausrunde',
      distanceM: 10000,
      gainM: 180,
    );
    setUp(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      tmp = await Directory.systemTemp.createTemp('kk_env');
      store = RouteStore(tmp);
      await store.save(summary, route);
      asked = [];
      online = true;
    });
    tearDown(() => tmp.delete(recursive: true));

    final terrain = <Uri, Uint8List>{};
    EnvironmentSource source() => EnvironmentSource(
      client: MockClient((r) async {
        asked.add(r.url);
        expect(r.headers['User-Agent'], startsWith('Kellerkind'));
        if (!online) throw const SocketException('offline');
        final p = r.url.pathSegments;
        final id = (
          z: int.parse(p[p.length - 3]),
          x: int.parse(p[p.length - 2]),
          y: int.parse(p.last.split('.').first),
        );
        return http.Response.bytes(
          r.url.path.endsWith('.png')
              ? terrain[r.url] ??= writeTerrain(id, _height)
              : gzip.encode(writeTile(id, _features)),
          200,
        );
      }),
    );
    EnvironmentLoader loader({EnvironmentSource? from}) => EnvironmentLoader(
      route: route,
      store: store,
      source: from,
      retry: const [Duration(milliseconds: 20)],
    );

    test('starts at the rider, stores everything, then needs no net', () async {
      final first = loader(from: source());
      final order = <int>[];
      first.environment.addListener(() {
        for (var i = 0; i < first.environment.sectionCount; i++) {
          if (first.environment[i] != null && !order.contains(i)) order.add(i);
        }
      });
      await first.run(() => 4500);
      expect(first.status, EnvironmentStatus.complete);
      expect(order, [2, 3, 4, 5, 0, 1]);
      // Neighbours share their tiles; only the jump back to the start needs
      // some again.
      expect(asked.length - asked.toSet().length, lessThan(4));
      first.dispose();

      asked.clear();
      final second = loader(from: source());
      await second.run(() => 0);
      expect(second.environment.complete, isTrue);
      expect(second.environment[0]!.buildings, hasLength(2));
      expect(asked, isEmpty);
      second.dispose();
    });

    test('offline: waits, then goes on', () async {
      online = false;
      final l = loader(from: source());
      final states = <EnvironmentStatus>[];
      l.addListener(() {
        states.add(l.status);
        if (l.status == EnvironmentStatus.waiting) online = true;
      });
      await l.run(() => 0);
      expect(states, [
        EnvironmentStatus.loading,
        EnvironmentStatus.waiting,
        EnvironmentStatus.loading,
        EnvironmentStatus.complete,
      ]);
      l.dispose();
    });

    test(
      'leaving the ride stops loading; a damaged line is made again',
      () async {
        final l = loader(from: source());
        l.environment.addListener(l.dispose);
        await l.run(() => 0);
        final f = File('${tmp.path}/a1.env');
        f.writeAsStringSync('half a line', mode: FileMode.append);
        final next = loader(from: source());
        await next.run(() => 0);
        expect(next.environment.complete, isTrue);
        next.dispose();
        final again = loader();
        await again.loadStored();
        expect(again.environment.complete, isTrue);
        again.dispose();
      },
    );
  });
}
