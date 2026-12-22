/// What stands where along a route, for the drawing in `route_scene.dart`.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import '../../routes/environment/route_environment.dart';
import '../../routes/route_plan.dart';
import '../../routes/route_profile.dart';

/// Landscape of places whose real surroundings are not known.
enum InventedLand { meadow, field, forest, village, alpine }

enum PlantKind { conifer, leafTree, rock }

/// A tree or rock beside the road.
class Plant {
  const Plant(this.kind, this.at, this.lateral, this.height);
  final PlantKind kind;
  final double at;
  final double lateral;
  final double height;
}

/// A section of the real environment, prepared for drawing.
class SceneSection {
  SceneSection._(this.data, this.openTo, this.lines, this.objects);

  final EnvironmentSection data;

  /// How far one can look from the road before trees block the view, by
  /// point and side (left first), in metres.
  final Float32List openTo;

  /// Without what is hidden behind trees.
  final List<EnvironmentLine> lines;

  /// [Plant]s and [SceneBuilding]s in the order of their distance.
  final List<Object> objects;
}

/// A building with the corners of its walls.
class SceneBuilding {
  SceneBuilding(this.data, this.look, RoutePlan plan)
    : corners = _corners(data),
      places = _places(data, plan),
      _reach =
          (data.halfLength * math.cos(data.angle)).abs() +
          (data.halfWidth * math.sin(data.angle)).abs();

  final EnvironmentBuilding data;

  /// Random number 0..1, for the colours.
  final double look;

  /// Metres along the route and beside it: the front left, front right,
  /// back right and back left corner seen along the long side.
  final List<(double, double)> corners;

  /// The same corners on the map. The house is a true box there, also in a
  /// bend.
  final List<MapPoint> places;

  /// Elevation of the ground along each wall, evenly spaced from its corner to
  /// the next one, and the state of the surroundings it was measured in.
  List<List<double>>? _feet;
  int _feetState = -1;
  final double _reach;

  /// Where the building begins.
  double get from => data.at - _reach;

  double get to => data.at + _reach;

  /// Halls and tall blocks have flat roofs.
  bool get flatRoof =>
      data.height > 13 || data.halfWidth > 9 || data.halfLength > 22;

  static List<(double, double)> _corners(EnvironmentBuilding b) =>
      _box(b, (b.at, b.lateral), b.angle);

  static List<MapPoint> _places(EnvironmentBuilding b, RoutePlan plan) {
    final (north, east) = plan.forwardAt(b.at);
    return _box(
      b,
      plan.placeAt(b.at, b.lateral),
      math.atan2(east, north) + b.angle,
    );
  }

  static List<(double, double)> _box(
    EnvironmentBuilding b,
    (double, double) middle,
    double angle,
  ) {
    final c = math.cos(angle), s = math.sin(angle);
    (double, double) corner(double u, double v) =>
        (middle.$1 + u * c - v * s, middle.$2 + u * s + v * c);
    final l = b.halfLength, w = b.halfWidth;
    return [corner(-l, -w), corner(-l, w), corner(l, w), corner(l, -w)];
  }
}

/// Decides what stands where along a route: the real surroundings where
/// [environment] has them, an invented landscape elsewhere.
class RouteScenery {
  RouteScenery(this.route, [this.environment])
    : _seed = stableHash(route.id),
      plan = RoutePlan.of(route);

  final RouteProfile route;
  final RouteEnvironment? environment;
  final int _seed;

  /// Where the road runs on the map.
  final RoutePlan plan;

  /// Direction of the road at each point in radians, clockwise from north.
  late final Float32List _heading = _headings(plan);

  /// From this strip on (20 m beside the road) a forest is drawn as a solid
  /// block instead of single trees.
  static const canopyStrip = 2;
  static const canopyHeight = 10.0;

  /// Above this there are no fields and few trees, in metres.
  static const _treeLine = 1700.0;

  static Float32List _headings(RoutePlan plan) {
    final out = Float32List(plan.north.length);
    var last = 0.0;
    for (var i = 0; i < out.length; i++) {
      final (north, east) = plan.forwardAt(i * plan.stepM);
      final h = math.atan2(east, north);
      // Go on turning instead of jumping at south.
      out[i] = last = h + ((last - h) / (2 * math.pi)).round() * 2 * math.pi;
    }
    return out;
  }

  /// Direction of the road in radians. Goes through the points in a smooth
  /// curve, so the view does not turn in jerks.
  double headingAt(double meters) {
    final last = _heading.length - 1;
    final x = (meters / route.stepM).clamp(0.0, last.toDouble());
    final i = x.round(), t = x - i;
    final before = _heading[math.max(0, i - 1)];
    final after = _heading[math.min(last, i + 1)];
    return before * (0.5 - t) * (0.5 - t) / 2 +
        _heading[i] * (0.75 - t * t) +
        after * (0.5 + t) * (0.5 + t) / 2;
  }

  /// How sharply the road bends in radians per metre, right is positive.
  /// Taken over a few metres, so it changes gradually.
  double curvatureAt(double meters) {
    const before = 8.0, after = 14.0;
    return (headingAt(meters + after) - headingAt(meters - before)) /
        (before + after);
  }

  /// Pseudo random number 0..1, fixed for a place ([n]) and purpose.
  double random(int n, int purpose) {
    var h = (_seed ^ (n * 0x27D4EB2D) ^ (purpose * 0x165667B1)) & 0xFFFFFFFF;
    h = ((h ^ (h >> 15)) * 0x2C1B3C6D) & 0xFFFFFFFF;
    h = ((h ^ (h >> 12)) * 0x297A2D39) & 0xFFFFFFFF;
    return ((h ^ (h >> 15)) & 0xFFFFFF) / 0xFFFFFF;
  }

  /// Smooth random curve through [random], -1..1.
  double wave(double x, int purpose) {
    final i = x.floor();
    final f = x - i;
    final a = random(i, purpose), b = random(i + 1, purpose);
    return (a + (b - a) * f * f * (3 - 2 * f)) * 2 - 1;
  }

  InventedLand inventedLandAt(double meters, int side) {
    if (route.elevationAt(meters) > _treeLine) return InventedLand.alpine;
    // Large areas of one kind, with single plots of something else.
    final area = wave(meters / 700, 10 + side);
    final plot = random(meters ~/ 120, 20 + side);
    if (area > 0.45) return InventedLand.forest;
    if (area < -0.55) {
      return plot < 0.5 ? InventedLand.village : InventedLand.meadow;
    }
    return plot < 0.35 ? InventedLand.field : InventedLand.meadow;
  }

  /// How much higher the invented land is [lateral] metres beside the road.
  /// Straight between the points of the route, like all of the ground, so it
  /// can be drawn exactly.
  double inventedRise(double meters, int side, double lateral) {
    final x = meters / route.stepM, i = x.floor();
    double at(int point) => wave(point * route.stepM / 170, 30 + side);
    final a = at(i);
    return math.max(0, lateral - EnvironmentSection.verge) *
        0.11 *
        (a + (at(i + 1) - a) * (x - i));
  }

  /// The middle between the two points of the route around [meters]. What the
  /// ground looks like is decided there for the whole piece in between, however
  /// finely it is cut for drawing.
  double middleOf(double meters) =>
      ((meters / route.stepM).floor() + 0.5) * route.stepM;

  /// Elevation of the ground as it is drawn.
  double surfaceAt(double meters, double lateral) =>
      route.elevationAt(meters) +
      (sectionAt(meters) == null
          ? inventedRise(meters, lateral < 0 ? -1 : 1, lateral.abs())
          : groundAt(meters, lateral));

  /// Elevation of the ground along the walls of [b]. They stand right on it:
  /// if they went on below, the ground would seem to slip away under them.
  List<List<double>> feetOf(SceneBuilding b) {
    final state = environment?.loadedCount ?? 0;
    if (b._feet case final known? when b._feetState == state) return known;
    b._feetState = state;
    return b._feet = [
      for (var i = 0; i < 4; i++)
        () {
          final j = (i + 1) % 4;
          final (n0, e0) = b.places[i];
          final (n1, e1) = b.places[j];
          final a0 = b.corners[i].$1, a1 = b.corners[j].$1;
          final length = (i.isEven ? b.data.halfWidth : b.data.halfLength) * 2;
          final parts = (length / 2).ceil().clamp(1, 24);
          return [
            for (var k = 0; k <= parts; k++)
              () {
                final t = k / parts;
                final p = (n0 + (n1 - n0) * t, e0 + (e1 - e0) * t);
                // In a bend the first guess can be some way off.
                var at = a0 + (a1 - a0) * t;
                var lateral = 0.0;
                for (var q = 0; q < 3; q++) {
                  (at, lateral) = plan.besideAt(p, at);
                }
                return surfaceAt(at, lateral);
              }(),
          ];
        }(),
    ];
  }

  final Map<int, SceneBuilding?> _inventedHouses = {};

  /// House number [n] of the invented landscape, with its front [lateral]
  /// metres beside the road. There is none where it would reach over to the
  /// ground of another part of the road, as in a hairpin.
  SceneBuilding? inventedHouse(int n, double at, double lateral, double size) {
    if (_inventedHouses.length > 500) _inventedHouses.clear();
    return _inventedHouses.putIfAbsent(n, () {
      final look = random(n ~/ 2, 80);
      final halfLength = 3.75 + size * 1.5, halfWidth = 3.25 + look * 1.25;
      final house = SceneBuilding(
        EnvironmentBuilding(
          at: at + halfLength,
          lateral: lateral + (lateral < 0 ? -halfWidth : halfWidth),
          halfLength: halfLength,
          halfWidth: halfWidth,
          height: 5 + size * 3,
          angle: 0,
        ),
        look,
        plan,
      );
      return house.corners.every((c) => isOwnSide(c.$1, c.$2)) ? house : null;
    });
  }

  // ---- The real surroundings ----

  final Map<int, SceneSection> _sections = {};

  /// Null where nothing is known (yet).
  SceneSection? sectionAt(double meters) {
    final index = environment?.indexAt(meters);
    return index == null ? null : _section(index);
  }

  SceneSection? _section(int index) {
    final data = environment![index];
    if (data == null) return null;
    final known = _sections[index];
    if (known != null) return known;
    // Two or three sections are in view; the rest need not stay prepared.
    if (_sections.length > 4) _sections.clear();
    return _sections[index] = _prepare(data);
  }

  /// The sections that have something between [from] and [to].
  Iterable<SceneSection> sectionsBetween(double from, double to) sync* {
    final e = environment;
    if (e == null) return;
    for (var i = e.indexAt(from); i <= e.indexAt(to); i++) {
      if (_section(i) case final s?) yield s;
    }
  }

  int _pointAt(double meters) =>
      (meters / route.stepM + 1e-6).floor().clamp(0, _heading.length - 1);

  /// The land in all strips of one side, or null where it is unknown.
  Land landAt(SceneSection s, double meters, int side, int strip) {
    final p = _localPoint(s.data, _pointAt(meters));
    return Land.values[s.data.land[EnvironmentSection.slot(p, side, strip)]];
  }

  static int _localPoint(EnvironmentSection s, int point) =>
      (point - s.index * EnvironmentSection.pointsPerSection).clamp(
        0,
        s.points - 1,
      );

  bool overWater(SceneSection s, double meters) =>
      s.data.overWater[_localPoint(s.data, _pointAt(meters))] == 1;

  /// Half the width of the road in metres; wide or narrow like the real one.
  double roadHalfAt(double meters) {
    const usual = EnvironmentSection.usualRoadHalf;
    final e = environment;
    if (e == null) return usual;
    final x = (meters / route.stepM).clamp(0.0, _heading.length - 1.0);
    final i = math.min(x.floor(), _heading.length - 2);
    double? at(int point) {
      final s = e[point ~/ EnvironmentSection.pointsPerSection];
      return s == null ? null : s.roadHalf[_localPoint(s, point)] / 10;
    }

    final a = at(i) ?? at(i + 1) ?? usual;
    return a + ((at(i + 1) ?? a) - a) * (x - i);
  }

  /// Height of the ground above the road at the outer edge of [strip].
  double riseAt(double meters, int side, int strip) {
    final x = (meters / route.stepM).clamp(0.0, _heading.length - 1.0);
    final i = math.min(x.floor(), _heading.length - 2);
    double at(int point) {
      const n = EnvironmentSection.pointsPerSection;
      // At the edge of what is known, the last known ground goes on.
      final s = environment![point ~/ n] ?? environment![_pointAt(meters) ~/ n];
      if (s == null) return 0;
      final p = _localPoint(s, point);
      return s.rise[EnvironmentSection.slot(p, side, strip)];
    }

    final a = at(i);
    return a + (at(i + 1) - a) * (x - i);
  }

  /// The same at any distance beside the road.
  double groundAt(double meters, double lateral) {
    final side = lateral < 0 ? -1 : 1, d = lateral.abs();
    var inner = EnvironmentSection.verge, rise = 0.0;
    if (d <= inner) return 0;
    for (final (k, outer) in EnvironmentSection.strips.indexed) {
      final next = riseAt(meters, side, k);
      if (d <= outer) {
        return rise + (next - rise) * (d - inner) / (outer - inner);
      }
      inner = outer;
      rise = next;
    }
    return rise;
  }

  /// Rise per metre of the hills in compass direction [angle] (radians).
  double skylineAt(double meters, double angle, {required bool far}) {
    const every = EnvironmentSection.pointsPerSkyline;
    const directions = EnvironmentSection.skylineDirections;
    final e = environment!;
    final x = meters / route.stepM / every;
    final k = angle / (2 * math.pi) * directions;
    double view(int v) {
      const perSection = EnvironmentSection.pointsPerSection ~/ every;
      final s =
          e[(v ~/ perSection).clamp(0, e.sectionCount - 1)] ?? e.at(meters);
      if (s == null) return 0;
      final from =
          (v - s.index * perSection).clamp(0, s.skylines - 1) * directions;
      final sky = far ? s.farSkyline : s.nearSkyline;
      final i = k.floor();
      final a = sky[from + i % directions];
      return a + (sky[from + (i + 1) % directions] - a) * (k - i);
    }

    final v = math.max(0, x.floor());
    final a = view(v);
    return a + (view(v + 1) - a) * (x - v).clamp(0.0, 1.0);
  }

  SceneSection _prepare(EnvironmentSection data) {
    const strips = EnvironmentSection.strips;
    final first = data.index * EnvironmentSection.pointsPerSection;
    final openTo = Float32List(data.points * 2);
    for (var p = 0; p < data.points; p++) {
      for (final side in const [-1, 1]) {
        var open = double.infinity;
        for (var k = canopyStrip; k < strips.length; k++) {
          final land = data.land[EnvironmentSection.slot(p, side, k)];
          if (land == Land.forest.index) {
            open = strips[k - 1];
            break;
          }
        }
        openTo[p * 2 + (side < 0 ? 0 : 1)] = open;
      }
    }
    double openAt(double at, double lateral) {
      final p = _localPoint(data, _pointAt(at));
      return openTo[p * 2 + (lateral < 0 ? 0 : 1)];
    }

    final lines = [for (final l in data.lines) ..._visibleParts(l, openAt)];
    final all = [
      for (final (i, b) in data.buildings.indexed)
        if (b.lateral.abs() - b.halfWidth < openAt(b.at, b.lateral))
          SceneBuilding(b, random(first * 31 + i, 80), plan),
    ];
    // Seen from another bend of the road, a house can stand in the way.
    final buildings = [
      for (final b in all)
        if (!_onRoad(b) && !all.any((o) => _within(b.data, o.data))) b,
    ];
    double front(Object o) => o is Plant ? o.at : (o as SceneBuilding).from;
    final objects = <Object>[...buildings, ..._plants(data, lines, buildings)]
      ..sort((a, b) => front(a).compareTo(front(b)));
    return SceneSection._(data, openTo, lines, objects);
  }

  /// Parts of buildings are on the map too: whether the middle of [b] lies in
  /// the larger building [o].
  static bool _within(EnvironmentBuilding b, EnvironmentBuilding o) {
    final size = b.halfLength * b.halfWidth, other = o.halfLength * o.halfWidth;
    if (identical(b, o) || size >= other) return false;
    final dx = b.at - o.at, dy = b.lateral - o.lateral;
    final c = math.cos(o.angle), s = math.sin(o.angle);
    return (dx * c + dy * s).abs() < o.halfLength &&
        (dy * c - dx * s).abs() < o.halfWidth;
  }

  static const _loopM = 400.0;

  bool _onRoad(SceneBuilding b) {
    const clear = 2.5;
    final [a, right, _, back] = b.places;
    final l = b.data.halfLength * 2, w = b.data.halfWidth * 2;
    final (un, ue) = ((back.$1 - a.$1) / l, (back.$2 - a.$2) / l);
    final (vn, ve) = ((right.$1 - a.$1) / w, (right.$2 - a.$2) / w);
    for (var at = b.data.at - _loopM; at < b.data.at + _loopM; at += 3) {
      final (n, e) = plan.roadAt(at);
      final dn = n - a.$1, de = e - a.$2;
      final u = dn * un + de * ue, v = dn * vn + de * ve;
      if (u > -clear && u < l + clear && v > -clear && v < w + clear) {
        return true;
      }
    }
    return false;
  }

  final Map<int, bool> _own = {};

  /// The same for the invented object number [n], remembered.
  bool isOwnSideAt(int n, double at, double lateral) {
    if (_own.length > 2000) _own.clear();
    return _own[n] ??= isOwnSide(at, lateral);
  }

  /// Whether no other part of the road comes closer to this place, as in a
  /// hairpin, and none is just as close, as in the middle of a bend: the ground
  /// there comes to a point and has no clear height to stand on.
  bool isOwnSide(double at, double lateral) {
    if (plan.spreadAt(at, lateral) < 0.35) return false;
    final (n, e) = plan.placeAt(at, lateral);
    final closest = lateral.abs() - 1;
    for (var s = at - _loopM; s < at + _loopM; s += 8) {
      final (rn, re) = plan.roadAt(s);
      final dn = rn - n, de = re - e;
      if (dn * dn + de * de < closest * closest) return false;
    }
    return true;
  }

  static Iterable<EnvironmentLine> _visibleParts(
    EnvironmentLine l,
    double Function(double at, double lateral) openAt,
  ) sync* {
    var from = 0;
    for (var i = 0; i <= l.at.length; i++) {
      if (i < l.at.length &&
          l.lateral[i].abs() <= openAt(l.at[i], l.lateral[i]) + 2) {
        continue;
      }
      if (i - from >= 2) {
        yield EnvironmentLine(
          l.kind,
          Float32List.sublistView(l.at, from, i),
          Float32List.sublistView(l.lateral, from, i),
        );
      }
      from = i + 1;
    }
  }

  static const _plantEvery = 11.0;

  /// Distance from the road and how often there is something, by row.
  static const _rows = [(7.5, 4.0), (13.0, 6.0), (20.5, 3.0), (30.0, 25.0)];

  List<Plant> _plants(
    EnvironmentSection data,
    List<EnvironmentLine> lines,
    List<SceneBuilding> buildings,
  ) {
    final start = data.index * EnvironmentSection.pointsPerSection;
    final from = start * route.stepM;
    final to = (start + data.points) * route.stepM;
    final out = <Plant>[];
    for (var n = (from / _plantEvery).ceil(); n * _plantEvery < to; n++) {
      final base = n * _plantEvery;
      final near = [
        for (final l in lines)
          if (l.from < base + 15 && l.to > base - 5) l,
      ];
      final houses = [
        for (final b in buildings)
          if ((b.data.at - base).abs() <
              b.data.halfLength + b.data.halfWidth + 15)
            b.data,
      ];
      for (final (row, (lateral, width)) in _rows.indexed) {
        for (final side in const [-1, 1]) {
          final key = row * 2 + (side < 0 ? 0 : 1);
          final at = base + random(n, 90 + key) * _plantEvery * 0.8;
          final x = side * (lateral + random(n, 110 + key) * width);
          final p = _localPoint(data, _pointAt(at));
          if (data.overWater[p] == 1) continue;
          final strip = EnvironmentSection.strips.indexWhere(
            (e) => x.abs() < e,
          );
          final land =
              Land.values[data.land[EnvironmentSection.slot(p, side, strip)]];
          final high = route.elevationAt(at) > _treeLine;
          final density = switch (land) {
            Land.forest => const [0.45, 0.8, 0.95, 0.0][row],
            Land.meadow => high ? 0.05 : 0.12,
            Land.settlement => 0.2,
            Land.wetland => 0.2,
            Land.rock => 0.35,
            Land.field || Land.industrial => 0.04,
            Land.water || Land.ice || Land.sand => 0.0,
          };
          if (random(n, 50 + key) > density) continue;
          if (!isOwnSide(at, x)) continue;
          if (near.any((l) => _onLine(l, at, x)) ||
              houses.any((b) => _onBuilding(b, at, x))) {
            continue;
          }
          final size = random(n, 70 + key);
          if (land == Land.rock) {
            out.add(Plant(PlantKind.rock, at, x, 0.8 + size * 2));
            continue;
          }
          // The higher, the fewer broad-leaved trees.
          final conifers = ((route.elevationAt(at) - 200) / 900).clamp(
            land == Land.forest ? 0.4 : 0.1,
            0.9,
          );
          out.add(
            random(n, 130 + key) < conifers
                ? Plant(PlantKind.conifer, at, x, 8 + size * 7)
                : Plant(PlantKind.leafTree, at, x, 6 + size * 5),
          );
        }
      }
    }
    return out;
  }

  static bool _onLine(EnvironmentLine l, double at, double lateral) {
    final clear = l.kind.halfWidth + 1.5;
    for (var i = 0; i < l.at.length - 1; i++) {
      final dx = l.at[i + 1] - l.at[i], dy = l.lateral[i + 1] - l.lateral[i];
      final ex = at - l.at[i], ey = lateral - l.lateral[i];
      final l2 = dx * dx + dy * dy;
      final t = l2 == 0 ? 0.0 : ((ex * dx + ey * dy) / l2).clamp(0.0, 1.0);
      final ox = ex - t * dx, oy = ey - t * dy;
      if (ox * ox + oy * oy < clear * clear) return true;
    }
    return false;
  }

  static bool _onBuilding(EnvironmentBuilding b, double at, double lateral) {
    final dx = at - b.at, dy = lateral - b.lateral;
    final c = math.cos(b.angle), s = math.sin(b.angle);
    return (dx * c + dy * s).abs() < b.halfLength + 2 &&
        (dy * c - dx * s).abs() < b.halfWidth + 2;
  }
}
