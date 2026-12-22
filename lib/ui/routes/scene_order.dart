/// Puts the ground, the road and everything on it into the picture, in the
/// right order.
///
/// All of it has a fixed place on the map (`RoutePlan`). The ground is cut
/// into pieces across the road, each as wide as this part of the road is the
/// closest one. They are painted from far to near, so hills hide what lies
/// behind them. Trees, poles and houses come in between, sorted so that what
/// stands in front is painted later.
part of 'route_scene.dart';

/// A piece of ground or road; the higher [key], the earlier it is painted.
class _Ground {
  const _Ground(this.key, this.paint);
  final double key;
  final VoidCallback paint;
}

/// Something upright: a house with four [feet], or a tree with one.
class _Thing {
  _Thing(this.feet, this.paint, {double room = 0})
    : near = math.max(0, feet.map((f) => f.s).reduce(math.min) - room),
      middle = feet.map((f) => f.s).reduce((a, b) => a + b) / feet.length {
    for (final f in feet) {
      if (f.z < RouteScenePainter._near) {
        f.x < 0 ? left = double.negativeInfinity : right = double.infinity;
      } else {
        left = math.min(left, (f.x - room) / f.z);
        right = math.max(right, (f.x + room) / f.z);
      }
    }
  }

  final List<_Slice> feet;
  final VoidCallback paint;

  /// Metres from the eyes to the closest corner and on average.
  final double near, middle;

  /// Where it is in the picture, as metres to the right per metre ahead.
  double left = double.infinity, right = double.negativeInfinity;

  /// Whether one of its walls has the eyes and all of [other] on its outer
  /// side. Then it cannot hide any of it.
  bool clearOf(_Thing other) {
    if (feet.length < 3) return other.feet.length < 3 && middle > other.middle;
    for (var i = 0, j = feet.length - 1; i < feet.length; j = i++) {
      final a = feet[j], b = feet[i];
      final dx = b.x - a.x, dz = b.z - a.z;
      final length = math.sqrt(dx * dx + dz * dz);
      if (length < 0.1) continue;
      double outside(double x, double z) =>
          ((x - a.x) * dz - (z - a.z) * dx) / length;
      final c = feet[(i + 1) % feet.length];
      final sign = outside(c.x, c.z) < 0 ? 1.0 : -1.0;
      if (outside(0, 0) * sign <= 0) continue;
      // Houses in a row can overlap a little.
      final over = other.feet.length < 3 ? 0.1 : 1.0;
      if (other.feet.every((f) => outside(f.x, f.z) * sign > -over)) {
        return true;
      }
    }
    return false;
  }

  /// Far to near, but nothing before what it hides.
  static List<_Thing> sorted(List<_Thing> things) {
    things.sort((a, b) => b.middle.compareTo(a.middle));
    final before = List.generate(things.length, (_) => <int>[]);
    for (var i = 0; i < things.length; i++) {
      final a = things[i];
      for (var j = i + 1; j < things.length; j++) {
        final b = things[j];
        if (a.right <= b.left || b.right <= a.left) continue;
        // [b] is closer in the middle, so it usually comes later anyway.
        final aFree = a.clearOf(b), bFree = b.clearOf(a);
        if (bFree && !aFree) before[i].add(j);
        if (aFree && !bFree) before[j].add(i);
        if (aFree || bFree) continue;
        // A lamp that would stand inside a house is hidden by it.
        final tree = a.feet.length < 3, other = b.feet.length < 3;
        if (tree && !other) before[j].add(i);
        if (other && !tree) before[i].add(j);
      }
    }
    final out = <_Thing>[];
    final seen = List.filled(things.length, false);
    void add(int i) {
      if (seen[i]) return;
      seen[i] = true;
      before[i].forEach(add);
      out.add(things[i]);
    }

    for (var i = 0; i < things.length; i++) {
      add(i);
    }
    return out;
  }
}

extension _SceneOrder on RouteScenePainter {
  /// Metres between the places where the road is compared with itself.
  static const _probeEvery = 10.0;
  static const _wide = 900.0;
  static const _pavement = 12.0;

  void _paintSurroundings(Canvas canvas, double d) {
    final probes = _visibleRoad(d);
    final from = probes.first.at, to = probes.last.at;
    final slices = _slices(d, from, to);
    final ground = <_Ground>[];
    _addGround(canvas, ground, slices, probes);
    _addLines(canvas, ground, slices);
    // What is painted at the same distance keeps its order.
    final order = List.generate(ground.length, (i) => i)
      ..sort((a, b) {
        final c = ground[b].key.compareTo(ground[a].key);
        return c == 0 ? a - b : c;
      });
    final things = <_Thing>[];
    _addObjects(canvas, things, from, to);
    _addRoadside(canvas, things, from, to);
    var next = 0;
    for (final t in _Thing.sorted(things)) {
      // A footpath can run right along the wall, or a little under the box
      // that stands for the house: it must not be painted over the doors.
      while (next < order.length &&
          ground[order[next]].key >= t.near - _pavement) {
        ground[order[next++]].paint();
      }
      t.paint();
    }
    while (next < order.length) {
      ground[order[next++]].paint();
    }
  }

  /// The road in view, from behind the eyes to far ahead. It ends where the
  /// route comes back to a place it has already passed: there the same ground
  /// would be painted twice.
  List<_Slice> _visibleRoad(double d) {
    const every = _probeEvery, apart = 12.0, loop = 40.0;
    final start = (d / every).floor();
    final out = <_Slice>[_pointAt(start * every)];
    bool passed(_Slice p) => out.any((o) {
      if ((o.at - p.at).abs() < loop) return false;
      final dx = o.x - p.x, dz = o.z - p.z;
      return dx * dx + dz * dz < apart * apart;
    });
    for (var n = 1; n * every < RouteScenePainter._view; n++) {
      final p = _pointAt((start + n) * every);
      if (passed(p)) break;
      out.add(p);
    }
    final behind = <_Slice>[];
    for (var n = 1; n * every < RouteScenePainter._past; n++) {
      final p = _pointAt((start - n) * every);
      if (passed(p)) break;
      behind.add(p);
    }
    return [...behind.reversed, ...out];
  }

  /// Cross sections of the road at fixed places on the route: close together
  /// near the rider and in bends.
  List<_Slice> _slices(double d, double from, double to) {
    final out = <_Slice>[];
    const step = 5;
    for (var n = (from / step).round(); n * step <= to; n++) {
      final at = n * step.toDouble(), away = (at - d).abs();
      final every = away < 150 ? 1 : (away < 480 ? 3 : 6);
      if (n % every != 0 && n * step != from && n * step != to) {
        final bend =
            scenery.headingAt(at + step) - scenery.headingAt(at - step);
        if (bend.abs() < 0.05) continue;
      }
      out.add(_pointAt(at));
    }
    return out;
  }

  /// How far the ground beside each slice belongs to this part of the road
  /// and not to another one, as in a hairpin; left and right.
  List<(double, double)> _limits(List<_Slice> slices, List<_Slice> probes) => [
    for (final s in slices)
      () {
        var left = _wide, right = _wide;
        for (final p in probes) {
          if ((p.at - s.at).abs() < 6) continue;
          final dx = p.x - s.x, dz = p.z - s.z;
          final beside = dx * s.sideX + dz * s.sideZ;
          if (beside.abs() < 0.01) continue;
          final reach = (dx * dx + dz * dz) / (2 * beside);
          beside < 0
              ? left = math.min(left, -reach)
              : right = math.min(right, reach);
        }
        return (left, right);
      }(),
  ];

  // ---- The ground ----

  void _addGround(
    Canvas canvas,
    List<_Ground> out,
    List<_Slice> slices,
    List<_Slice> probes,
  ) {
    final limits = _limits(slices, probes);
    for (var i = 0; i < slices.length - 1; i++) {
      final near = slices[i], far = slices[i + 1];
      final section = scenery.sectionAt((near.at + far.at) / 2);
      for (final side in const [-1, 1]) {
        final a = side < 0 ? limits[i].$1 : limits[i].$2;
        final b = side < 0 ? limits[i + 1].$1 : limits[i + 1].$2;
        section == null
            ? _addInvented(canvas, out, near, far, side, a, b)
            : _addReal(
                canvas,
                out,
                section,
                i == 0 ? null : slices[i - 1],
                near,
                far,
                side,
                a,
                b,
              );
      }
      final edge = _roadHalf(near.at) + 3;
      if (_outside([
        near.beside(-edge),
        near.beside(edge),
        far.beside(-edge),
        far.beside(edge),
      ])) {
        continue;
      }
      out.add(
        _Ground(math.min(near.s, far.s), () {
          _paintRoad(canvas, near, far);
          if (section != null &&
              scenery.overWater(section, (near.at + far.at) / 2)) {
            _paintRailing(canvas, near, far);
          } else if (_look.drawn) {
            _paintTufts(canvas, near, far);
          }
        }),
      );
    }
  }

  /// A piece of ground on one [side], from [inner] to [outer] metres beside
  /// the road, cut off at [a] and [b] on the two slices. The heights are given
  /// for both edges, near and far.
  void _addPiece(
    Canvas canvas,
    List<_Ground> out,
    _Slice near,
    _Slice far,
    int side,
    double inner,
    double outer,
    double a,
    double b,
    Color color, {
    (double, double) nearRise = (0, 0),
    (double, double) farRise = (0, 0),
    void Function()? then,
  }) {
    if (inner >= a && inner >= b) return;
    _Slice at(_Slice s, double lateral, double limit, (double, double) rise) {
      final x = math.min(lateral, math.max(limit, 0.0));
      final t = ((x - inner) / (outer - inner)).clamp(0.0, 1.0);
      return s.beside(side * x, rise.$1 + (rise.$2 - rise.$1) * t);
    }

    final face = [
      at(far, inner, b, farRise),
      at(far, outer, b, farRise),
      at(near, outer, a, nearRise),
      at(near, inner, a, nearRise),
    ];
    if (_outside(face)) return;
    out.add(
      _Ground(face.map((c) => c.s).reduce(math.max), () {
        _fillFace(canvas, face, color);
        then?.call();
      }),
    );
  }

  void _addInvented(
    Canvas canvas,
    List<_Ground> out,
    _Slice near,
    _Slice far,
    int side,
    double a,
    double b,
  ) {
    const verge = RouteScenePainter._verge;
    final alt = RouteScenePainter._alternate(near, far);
    final land = scenery.inventedLandAt((near.at + far.at) / 2, side);
    double rise(_Slice s) => scenery.inventedRise(s.at, side, _wide);
    _addPiece(
      canvas,
      out,
      near,
      far,
      side,
      verge,
      _wide,
      a,
      b,
      _fog(_groundColor(land, alt), far.s),
      nearRise: (0, rise(near)),
      farRise: (0, rise(far)),
    );
    _addPiece(
      canvas,
      out,
      near,
      far,
      side,
      0,
      verge,
      a,
      b,
      _fog(_groundColor(InventedLand.meadow, !alt), far.s),
    );
  }

  void _addReal(
    Canvas canvas,
    List<_Ground> out,
    SceneSection section,
    _Slice? nearer,
    _Slice near,
    _Slice far,
    int side,
    double a,
    double b,
  ) {
    const strips = EnvironmentSection.strips;
    const verge = RouteScenePainter._verge;
    final alt = RouteScenePainter._alternate(near, far);
    final mid = (near.at + far.at) / 2;
    double rise(_Slice s, int strip) =>
        strip < 0 ? 0 : scenery.riseAt(s.at, side, strip);
    for (var k = 0; k < strips.length; k++) {
      final inner = k == 0 ? verge : strips[k - 1];
      if (inner >= a && inner >= b) break;
      final outer = k == strips.length - 1 ? _wide : strips[k];
      final land = scenery.landAt(section, mid, side, k);
      final canopy = RouteScenePainter._isCanopy(land, k);
      final up = canopy ? RouteScenery.canopyHeight : 0.0;
      final nearIn = rise(near, k - 1), nearOut = rise(near, k);
      final farIn = rise(far, k - 1), farOut = rise(far, k);
      _addPiece(
        canvas,
        out,
        near,
        far,
        side,
        inner,
        outer,
        a,
        b,
        _fog(
          canopy
              ? (alt ? _look.canopy.$1 : _look.canopy.$2)
              : _slopeColor(land, alt, (nearOut - nearIn) / (outer - inner)),
          far.s,
        ),
        nearRise: (nearIn + up, nearOut + up),
        farRise: (farIn + up, farOut + up),
        then: () {
          if (!canopy) {
            if (_look.drawn && near.s < 160 && outer <= a && outer <= b) {
              _inkSlope(
                canvas,
                near,
                far,
                (side * inner, nearIn, farIn),
                (side * outer, nearOut, farOut),
              );
            }
            return;
          }
          if (inner >= a || inner >= b) return;
          // Where the forest begins ahead …
          final before = nearer == null
              ? null
              : scenery.sectionAt((nearer.at + near.at) / 2);
          if (before != null &&
              !RouteScenePainter._isCanopy(
                scenery.landAt(before, (nearer!.at + near.at) / 2, side, k),
                k,
              )) {
            final end = math.min(outer, a);
            _patch(
              canvas,
              near,
              near,
              (side * inner, nearIn),
              (side * end, nearOut),
              (side * inner, nearIn + up),
              (side * end, nearOut + up),
              _fog(_look.canopyEdge.$1, far.s),
            );
          }
          // … and its edge along the road.
          if (!RouteScenePainter._isCanopy(
            scenery.landAt(section, mid, side, k - 1),
            k - 1,
          )) {
            _forestEdge(canvas, near, far, side * inner, nearIn, farIn);
          }
        },
      );
    }
    _addPiece(
      canvas,
      out,
      near,
      far,
      side,
      0,
      verge,
      a,
      b,
      _fog(
        _landColor(
          scenery.overWater(section, mid) ? Land.water : Land.meadow,
          !alt,
        ),
        far.s,
      ),
    );
  }

  // ---- Other roads, railways and rivers ----

  void _addLines(Canvas canvas, List<_Ground> out, List<_Slice> slices) {
    final from = slices.first.at, to = slices.last.at;
    for (final section in scenery.sectionsBetween(from, to)) {
      for (final l in section.lines) {
        if (l.to < from || l.from > to) continue;
        for (var i = 0; i < l.at.length - 1; i++) {
          _addPieces(canvas, out, slices, l, i, from, to);
        }
      }
    }
  }

  /// Direction across line [l] at its point [i] on the map, as long as half
  /// its width.
  MapPoint _across(EnvironmentLine l, int i) {
    final a = math.max(0, i - 1), b = math.min(l.at.length - 1, i + 1);
    final (n0, e0) = scenery.plan.placeAt(l.at[a], l.lateral[a]);
    final (n1, e1) = scenery.plan.placeAt(l.at[b], l.lateral[b]);
    final n = n1 - n0, e = e1 - e0;
    final length = math.sqrt(n * n + e * e);
    if (length < 0.01) return (0, l.kind.halfWidth);
    return (-e / length * l.kind.halfWidth, n / length * l.kind.halfWidth);
  }

  void _addPieces(
    Canvas canvas,
    List<_Ground> out,
    List<_Slice> slices,
    EnvironmentLine l,
    int i,
    double from,
    double to,
  ) {
    final a0 = l.at[i], a1 = l.at[i + 1];
    if (math.max(a0, a1) < from || math.min(a0, a1) > to) return;
    final l0 = l.lateral[i], l1 = l.lateral[i + 1];
    final near = math.min(_pointAt(a0).s, _pointAt(a1).s);
    if (near > RouteScenePainter._lineView) return;
    final (an0, ae0) = _across(l, i);
    final (an1, ae1) = _across(l, i + 1);
    // Short pieces close by, so lines follow the ground and the bends.
    final piece = near < 100 ? 8.0 : 20.0;
    final steps = math.max(
      1,
      (math.max((a1 - a0).abs(), (l1 - l0).abs()) / piece).ceil(),
    );
    final cuts = [for (var k = 0; k <= steps; k++) k / steps];
    // Everything ends at the ridden road. Other roads reach a little into it
    // where its edge is broken.
    final inset = _look.drawn && l.kind.paved ? 0.6 : 0.0;
    if (l0 != l1) {
      final half = math.max(
        0.0,
        _roadHalf((a0 + a1) / 2) - inset - l.kind.halfWidth,
      );
      for (final edge in [-half, half]) {
        final t = (edge - l0) / (l1 - l0);
        if (t > 0 && t < 1) cuts.add(t);
      }
      cuts.sort();
    }
    final plan = scenery.plan;
    for (var k = 0; k < cuts.length - 1; k++) {
      final t0 = cuts[k], t1 = cuts[k + 1];
      double mix(double p, double q, double t) => p + (q - p) * t;
      final s0 = mix(a0, a1, t0), s1 = mix(a0, a1, t1);
      final x0 = mix(l0, l1, t0), x1 = mix(l0, l1, t1);
      final middle = (x0 + x1) / 2;
      final edge = _roadHalf((s0 + s1) / 2) - inset;
      // What joins at an angle needs its full width up to the edge, so it goes
      // on for a bit, with its corners moved back to the edge.
      if (middle.abs() < edge - l.kind.halfWidth) continue;
      _Slice corner(double s, double x, double t, int way) {
        final (n, e) = plan.placeAt(s, x);
        final place = (n + way * mix(an0, an1, t), e + way * mix(ae0, ae1, t));
        if (x.abs() > 20) {
          return _seen(place, _route.elevationAt(s) + scenery.groundAt(s, x));
        }
        final (at, lateral) = plan.besideAt(place, s);
        final beside = middle < 0
            ? math.min(lateral, -edge)
            : math.max(lateral, edge);
        return _pointAt(at).beside(beside, scenery.groundAt(at, beside));
      }

      final face = [
        corner(s0, x0, t0, -1),
        corner(s1, x1, t1, -1),
        corner(s1, x1, t1, 1),
        corner(s0, x0, t0, 1),
      ];
      if (_outside(face)) continue;
      final closest = face.map((c) => c.s).reduce(math.min);
      // Beside the ridden road it comes before the road, which covers its end.
      final key = middle.abs() > 12
          ? closest
          : math.max(
              closest,
              _roadKey(slices, math.min(s0, s1) - l.kind.halfWidth) + 0.01,
            );
      final color = _fog(_look.lines[l.kind]!, closest);
      out.add(_Ground(key, () => _fillFace(canvas, face, color)));
    }
  }

  /// The key of the piece of road at [at].
  static double _roadKey(List<_Slice> slices, double at) {
    var low = 0, high = slices.length - 2;
    while (low < high) {
      final mid = (low + high + 1) >> 1;
      slices[mid].at <= at ? low = mid : high = mid - 1;
    }
    return math.min(slices[low].s, slices[low + 1].s);
  }

  // ---- What stands on the ground ----

  void _addObjects(Canvas canvas, List<_Thing> out, double from, double to) {
    for (final section in scenery.sectionsBetween(from, to)) {
      for (final o in section.objects) {
        if (o is Plant) {
          if (o.at < from || o.at > to) continue;
          final p = _pointAt(o.at).beside(o.lateral);
          if (p.s > RouteScenePainter._objectView ||
              p.z < 2 ||
              _outside([p], 6)) {
            continue;
          }
          out.add(_Thing([p], () => _paintPlant(canvas, o, p), room: 3));
          continue;
        }
        final b = o as SceneBuilding;
        if (b.to < from || b.from > to) continue;
        final feet = [for (final c in b.places) _seen(c, _eyeLevel)];
        if (_outside(feet, 2)) continue;
        final thing = _Thing(feet, () {
          final s = _distanceTo(feet);
          final (ground, _) = _groundOf(b);
          final middle = feet[0].mix(feet[2], 0.5);
          _growing(
            canvas,
            Offset(
              _x(middle, 0),
              _y(middle, ground - _eyeLevel - middle.height),
            ),
            s,
            RouteScenePainter._buildingView,
            () => _paintBuilding(canvas, b, s),
          );
        });
        if (thing.near < RouteScenePainter._buildingView) out.add(thing);
      }
    }
    _addInventedObjects(canvas, out, from, to);
  }

  /// Metres from the eyes to the closest wall of a house, so that details do
  /// not come and go with its corners.
  static double _distanceTo(List<_Slice> feet) {
    var best = double.infinity;
    for (var i = 0, j = feet.length - 1; i < feet.length; j = i++) {
      final a = feet[j], b = feet[i];
      final dx = b.x - a.x, dz = b.z - a.z;
      final t = (-(a.x * dx + a.z * dz) / math.max(0.01, dx * dx + dz * dz))
          .clamp(0.0, 1.0);
      final x = a.x + dx * t, z = a.z + dz * t;
      best = math.min(best, math.sqrt(x * x + z * z));
    }
    return best;
  }

  void _addInventedObjects(
    Canvas canvas,
    List<_Thing> out,
    double from,
    double to,
  ) {
    const every = RouteScenePainter._objectEvery;
    for (var n = (from / every).ceil(); n * every <= to; n++) {
      final at = n * every;
      if (scenery.sectionAt(at) != null) continue;
      final road = _pointAt(at);
      if (road.s > RouteScenePainter._objectView + 40) continue;
      for (final side in const [-1, 1]) {
        _addInventedObject(canvas, out, road, n, side);
      }
    }
  }

  void _addInventedObject(
    Canvas canvas,
    List<_Thing> out,
    _Slice road,
    int n,
    int side,
  ) {
    final land = scenery.inventedLandAt(road.at, side);
    final chance = scenery.random(n, 50 + side);
    final density = switch (land) {
      InventedLand.forest => 0.95,
      InventedLand.meadow => 0.28,
      InventedLand.field => 0.08,
      InventedLand.village => 0.5,
      InventedLand.alpine => 0.2,
    };
    if (chance > density) return;
    final place = scenery.random(n, 60 + side);
    final size = scenery.random(n, 70 + side);
    final spread = land == InventedLand.forest ? 14.0 : 30.0;
    final lateral = side * (RouteScenePainter._verge + 2.5 + place * spread);
    final rise = scenery.inventedRise(road.at, side, lateral.abs());
    final house = land == InventedLand.village && size > 0.35;
    final p = road.beside(house ? lateral + side * 5 : lateral);
    if (p.s > RouteScenePainter._objectView || p.z < 2 && !house) return;
    if (!scenery.isOwnSideAt(n * 2 + (side < 0 ? 0 : 1), road.at, lateral)) {
      return;
    }
    void add(List<_Slice> feet, double room, VoidCallback paint) {
      if (_outside(feet, math.max(room, 2))) return;
      out.add(
        _Thing(
          feet,
          () => _growing(
            canvas,
            Offset(_x(p, 0), _y(p, rise)),
            p.s,
            RouteScenePainter._objectView,
            paint,
          ),
          room: room,
        ),
      );
    }

    if (house && _look.drawn) {
      final corners = _inventedPlot(n, road.at, lateral, size);
      final ground = _route.elevationAt(road.at) + rise;
      final feet = [for (final c in corners) _seen(c, ground)];
      add(
        feet,
        0,
        () => _drawnHouse(
          canvas,
          _Plot(corners, ground, ground - 1.5),
          s: _distanceTo(feet),
          at: road.at,
          side: side,
          height: 5 + size * 3,
          look: scenery.random(n, 80),
          seed: n * 90,
          city: false,
        ),
      );
    } else if (house) {
      if (p.z > 2) add([p], 6, () => _house(canvas, p, 0, rise, n, size));
    } else if (land == InventedLand.alpine) {
      add([p], 3, () => _rock(canvas, p, 0, rise, 0.8 + size * 2));
    } else if (land == InventedLand.forest ? place < 0.7 : size > 0.7) {
      add([p], 3, () => _conifer(canvas, p, 0, rise, 7 + size * 7));
    } else {
      add([p], 3, () => _leafTree(canvas, p, 0, rise, 5 + size * 4));
    }
  }

  // ---- Along the road ----

  /// [away] metres from the edge of the road, but in front of the houses, which
  /// stand 5.5 m from its middle or further.
  double _beside(double at, double away) {
    final half = _roadHalf(at);
    return math.min(half + away, math.max(half + 0.5, 4.7));
  }

  /// Posts, lamps, signs and telegraph poles.
  void _addRoadside(Canvas canvas, List<_Thing> out, double from, double to) {
    /// Calls [add] for every place [every] metres that can be seen.
    void places(
      double every,
      double view,
      double Function(int n, double at) lateral,
      void Function(int n, _Slice p) paint, {
      double room = 0.5,
    }) {
      for (var n = (from / every).ceil(); n * every <= to; n++) {
        final at = n * every;
        final x = lateral(n, at);
        if (x.isNaN) continue;
        final p = _pointAt(at).beside(x);
        if (p.s > view || p.z < 1.2 || _outside([p], 2.5)) continue;
        out.add(_Thing([p], () => paint(n, p), room: room));
      }
    }

    const none = double.nan;
    bool bridge(double at) {
      final section = scenery.sectionAt(at);
      return section != null && scenery.overWater(section, at);
    }

    final end = _route.lengthM;
    if (end >= from && end <= to) {
      final p = _pointAt(end), half = _roadHalf(end) + 1;
      if (p.z > 1.2) {
        out.add(_Thing([p], () => _paintFinish(canvas, p), room: half));
      }
    }
    if (!_look.drawn) {
      for (final side in const [-1, 1]) {
        places(
          RouteScenePainter._postEvery,
          200,
          (n, at) => bridge(at) ? none : side * (_roadHalf(at) + 0.8),
          (n, p) => _paintPost(canvas, p),
        );
      }
      if (_look.night) {
        places(
          35,
          RouteScenePainter._objectView,
          (n, at) {
            final side = n.isEven ? 1 : -1;
            return _inTown(at, side) ? side * (_roadHalf(at) + 1.6) : none;
          },
          (n, p) => _paintLamp(canvas, p, n.isEven ? 1 : -1),
          room: 1.5,
        );
      }
      return;
    }
    places(
      32,
      RouteScenePainter._objectView,
      // The telegraph poles stand on the left.
      (n, at) => _inTown(at, 1) ? _beside(at, 2.3) : none,
      (n, p) => _paintLantern(canvas, p),
      room: 1.5,
    );
    places(
      170,
      240,
      (n, at) => scenery.random(n, 420) > 0.5 || bridge(at) || _inTown(at, 1)
          ? none
          : _roadHalf(at) + 1.5,
      (n, p) => _paintWarning(canvas, p),
    );
    places(
      1000,
      200,
      (n, at) => n <= 0 || bridge(at) ? none : _roadHalf(at) + 1.2,
      (n, p) => _paintMilestone(canvas, p),
    );
    const every = _SceneStyles._poleEvery;
    for (var n = (from / every).ceil(); n * every <= to; n++) {
      if (bridge(n * every)) continue;
      final p = _poleAt(n);
      if (p.s > RouteScenePainter._objectView) continue;
      final next = (n + 1) * every <= to ? _poleAt(n + 1) : null;
      if (_outside([p, ?next], 2)) continue;
      out.add(_Thing([p], () => _paintPole(canvas, n, p, next), room: 1));
    }
  }
}
