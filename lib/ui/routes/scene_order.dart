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

/// A flat piece of another road or a river; [middle] metres beside the road.
class _LinePiece {
  const _LinePiece(this.from, this.to, this.middle, this.corners);
  final double from, to, middle;
  final List<(MapPoint, double)> corners;
}

class _LinePieces {
  const _LinePieces(this.inset, this.state, this.pieces);
  final double inset;
  final int state;
  final List<_LinePiece> pieces;
}

/// What a frame has painted, for tests: each face as places relative to the
/// eyes, metres to the right, ahead and up.
@visibleForTesting
class PaintedFaces {
  final ground = <List<(double, double, double)>>[];
  final lines = <List<(double, double, double)>>[];

  /// The lower edge of walls, and the feet of trees, poles and lamps.
  final walls = <List<(double, double, double)>>[];
  final feet = <(double, double, double)>[];

  /// The rims of shadows and pools of light.
  final patches = <List<(double, double, double)>>[];
}

List<(double, double, double)> _probe(List<_Slice> face) => [
  for (final p in face) (p.x, p.z, p.height),
];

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
    final things = <_Thing>[];
    _addObjects(canvas, ground, things, from, to);
    _addRoadside(canvas, ground, things, from, to);
    // What is painted at the same distance keeps its order.
    final order = List.generate(ground.length, (i) => i)
      ..sort((a, b) {
        final c = ground[b].key.compareTo(ground[a].key);
        return c == 0 ? a - b : c;
      });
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

  /// Cross sections of the road at fixed places on the route: at every point of
  /// the route, as the ground is straight between them, and closer together
  /// near the rider and in bends. Finer cuts do not change its shape.
  List<_Slice> _slices(double d, double from, double to) {
    final out = <_Slice>[];
    final parts = math.max(1, (_route.stepM / 5).ceil());
    final step = _route.stepM / parts;
    final first = (from / step).ceil(), last = (to / step).floor();
    for (var n = first; n <= last; n++) {
      final at = n * step;
      if (n % parts != 0 && n != first && n != last && (at - d).abs() > 150) {
        final bend =
            scenery.headingAt(at + step) - scenery.headingAt(at - step);
        if (bend.abs() < 0.05) continue;
      }
      out.add(_pointAt(at));
    }
    return out;
  }

  /// A place on the ground beside the road.
  _Slice _onGround(double at, double lateral) => _pointAt(at)
      .beside(lateral, scenery.surfaceAt(at, lateral) - _route.elevationAt(at));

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
        painted?.ground.add(_probe(face));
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
    final alt = _alternate(near, far);
    final land = scenery.inventedLandAt(
      scenery.middleOf((near.at + far.at) / 2),
      side,
    );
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
    final alt = _alternate(near, far);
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
      final middle = scenery.middleOf(mid);
      final slope =
          (scenery.riseAt(middle, side, k) -
              (k == 0 ? 0 : scenery.riseAt(middle, side, k - 1))) /
          (strips[k] - inner);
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
              : _slopeColor(land, alt, slope),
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
        for (final piece in _piecesOf(l)) {
          if (piece.to < from || piece.from > to) continue;
          _addLinePiece(canvas, out, slices, l, piece);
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

  static final Expando<_LinePieces> _pieces = Expando();

  /// The line cut into flat pieces that lie on the ground. They stay the same
  /// for the whole ride.
  List<_LinePiece> _piecesOf(EnvironmentLine l) {
    // Other roads reach a little into the ridden one where its edge is broken.
    final inset = _look.drawn && l.kind.paved ? 0.6 : 0.0;
    final state = scenery.environment?.loadedCount ?? 0;
    final known = _pieces[l];
    if (known != null && known.inset == inset && known.state == state) {
      return known.pieces;
    }
    final out = <_LinePiece>[];
    for (var i = 0; i < l.at.length - 1; i++) {
      _cutLine(out, l, i, inset);
    }
    _pieces[l] = _LinePieces(inset, state, out);
    return out;
  }

  void _cutLine(List<_LinePiece> out, EnvironmentLine l, int i, double inset) {
    final a0 = l.at[i], a1 = l.at[i + 1];
    final l0 = l.lateral[i], l1 = l.lateral[i + 1];
    final (an0, ae0) = _across(l, i);
    final (an1, ae1) = _across(l, i + 1);
    // Short pieces, so lines follow the ground and the bends, and cuts
    // wherever the ground has an edge.
    final steps = math.max(
      1,
      (math.max((a1 - a0).abs(), (l1 - l0).abs()) / 8).ceil(),
    );
    final cuts = [for (var k = 0; k <= steps; k++) k / steps];
    void cutAt(double t) {
      if (t > 0 && t < 1) cuts.add(t);
    }

    if (a0 != a1) {
      final step = _route.stepM;
      for (
        var n = (math.min(a0, a1) / step).ceil();
        n * step < math.max(a0, a1);
        n++
      ) {
        cutAt((n * step - a0) / (a1 - a0));
      }
    }
    if (l0 != l1) {
      // Everything ends at the ridden road.
      final half = math.max(
        0.0,
        _roadHalf((a0 + a1) / 2) - inset - l.kind.halfWidth,
      );
      for (final edge in [
        half,
        RouteScenePainter._verge,
        ...EnvironmentSection.strips,
      ]) {
        cutAt((edge - l0) / (l1 - l0));
        cutAt((-edge - l0) / (l1 - l0));
      }
    }
    cuts.sort();
    final plan = scenery.plan;
    for (var k = 0; k < cuts.length - 1; k++) {
      final t0 = cuts[k], t1 = cuts[k + 1];
      if (t1 - t0 < 1e-6) continue;
      double mix(double p, double q, double t) => p + (q - p) * t;
      final s0 = mix(a0, a1, t0), s1 = mix(a0, a1, t1);
      final x0 = mix(l0, l1, t0), x1 = mix(l0, l1, t1);
      final middle = (x0 + x1) / 2;
      final edge = _roadHalf((s0 + s1) / 2) - inset;
      // What joins at an angle needs its full width up to the edge, so it goes
      // on for a bit, with its corners moved back to the edge.
      if (middle.abs() < edge - l.kind.halfWidth) continue;
      (MapPoint, double) corner(double s, double x, double t, int way) {
        final (n, e) = plan.placeAt(s, x);
        final (at, lateral) = plan.besideAt((
          n + way * mix(an0, an1, t),
          e + way * mix(ae0, ae1, t),
        ), s);
        final beside = middle < 0
            ? math.min(lateral, -edge)
            : math.max(lateral, edge);
        return (plan.placeAt(at, beside), scenery.surfaceAt(at, beside));
      }

      out.add(
        _LinePiece(
          math.min(s0, s1) - l.kind.halfWidth,
          math.max(s0, s1) + l.kind.halfWidth,
          middle,
          [
            corner(s0, x0, t0, -1),
            corner(s1, x1, t1, -1),
            corner(s1, x1, t1, 1),
            corner(s0, x0, t0, 1),
          ],
        ),
      );
    }
  }

  void _addLinePiece(
    Canvas canvas,
    List<_Ground> out,
    List<_Slice> slices,
    EnvironmentLine l,
    _LinePiece piece,
  ) {
    final face = [
      for (final (place, height) in piece.corners) _seen(place, height),
    ];
    if (_outside(face)) return;
    final closest = face.map((c) => c.s).reduce(math.min);
    // They fade in, so no end of a road crawls ahead of the rider.
    final visible = ((RouteScenePainter._lineView - closest) / 60).clamp(
      0.0,
      1.0,
    );
    if (visible == 0) return;
    // Beside the ridden road it comes before the road, which covers its end.
    final key = piece.middle.abs() > 12
        ? closest
        : math.max(closest, _roadKey(slices, piece.from) + 0.01);
    final color = _fog(
      _look.lines[l.kind]!,
      closest,
    ).withValues(alpha: visible);
    out.add(
      _Ground(key, () {
        painted?.lines.add(_probe(face));
        _fillFace(canvas, face, color);
      }),
    );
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

  void _addShadow(
    Canvas canvas,
    List<_Ground> ground,
    _Slice p,
    double lateral,
    double r,
  ) {
    ground.add(
      _Ground(
        math.max(0, p.s - r),
        () => _paintPatch(
          canvas,
          p.at,
          lateral,
          r * 0.75,
          r * 1.2,
          _look.ink!.withValues(alpha: 0.22 * _SceneHouses._fade(p.s, 90, 130)),
        ),
      ),
    );
  }

  /// Trees throw a shadow in the drawn theme only.
  void _addPlant(
    Canvas canvas,
    List<_Ground> ground,
    List<_Thing> out,
    Plant o,
    _Slice p,
  ) {
    if (_look.drawn &&
        o.kind != PlantKind.rock &&
        p.s < RouteScenePainter._detailView) {
      final r = o.height * (o.kind == PlantKind.conifer ? 0.21 : 0.31);
      _addShadow(canvas, ground, p, o.lateral, r);
    }
    out.add(_Thing([p], () => _paintPlant(canvas, o, p), room: 3));
  }

  void _addObjects(
    Canvas canvas,
    List<_Ground> ground,
    List<_Thing> out,
    double from,
    double to,
  ) {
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
          _addPlant(canvas, ground, out, o, p);
          continue;
        }
        _addBuilding(canvas, out, o as SceneBuilding, from, to);
      }
    }
    _addInventedObjects(canvas, ground, out, from, to);
  }

  void _addBuilding(
    Canvas canvas,
    List<_Thing> out,
    SceneBuilding b,
    double from,
    double to, [
    double view = RouteScenePainter._buildingView,
  ]) {
    if (b.to < from || b.from > to) return;
    final feet = [for (final c in b.places) _seen(c, _eyeLevel)];
    if (_outside(feet, 2)) return;
    final thing = _Thing(feet, () {
      final s = _distanceTo(feet);
      final (ground, _) = _groundOf(b);
      final middle = feet[0].mix(feet[2], 0.5);
      _growing(
        canvas,
        Offset(_x(middle, 0), _y(middle, ground - _eyeLevel - middle.height)),
        s,
        view,
        () => _paintBuilding(canvas, b, s),
      );
    });
    if (thing.near < view) out.add(thing);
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
    List<_Ground> ground,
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
        _addInventedObject(canvas, ground, out, road, n, side, from, to);
      }
    }
  }

  void _addInventedObject(
    Canvas canvas,
    List<_Ground> ground,
    List<_Thing> out,
    _Slice road,
    int n,
    int side,
    double from,
    double to,
  ) {
    final land = scenery.inventedLandAt(scenery.middleOf(road.at), side);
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
    final key = n * 2 + (side < 0 ? 0 : 1);
    if (!scenery.isOwnSideAt(key, road.at, lateral)) return;
    if (land == InventedLand.village && size > 0.35) {
      final house = scenery.inventedHouse(key, road.at, lateral, size);
      if (house == null) return;
      return _addBuilding(
        canvas,
        out,
        house,
        from,
        to,
        RouteScenePainter._objectView,
      );
    }
    final p = road.beside(lateral);
    if (p.s > RouteScenePainter._objectView || p.z < 2 || _outside([p], 6)) {
      return;
    }
    final (kind, height) = land == InventedLand.alpine
        ? (PlantKind.rock, 0.8 + size * 2)
        : (land == InventedLand.forest ? place < 0.7 : size > 0.7)
        ? (PlantKind.conifer, 7 + size * 7)
        : (PlantKind.leafTree, 5 + size * 4);
    _addPlant(canvas, ground, out, Plant(kind, road.at, lateral, height), p);
  }

  // ---- Along the road ----

  /// [away] metres from the edge of the road, but in front of the houses, which
  /// stand 5.5 m from its middle or further.
  double _beside(double at, double away) {
    final half = _roadHalf(at);
    return math.min(half + away, math.max(half + 0.5, 4.7));
  }

  /// Posts, lamps, signs and telegraph poles.
  void _addRoadside(
    Canvas canvas,
    List<_Ground> ground,
    List<_Thing> out,
    double from,
    double to,
  ) {
    /// Calls [add] for every place [every] metres that can be seen.
    void places(
      double every,
      double view,
      double Function(int n, double at) lateral,
      void Function(int n, _Slice p) paint, {
      double room = 0.5,
      bool light = false,
    }) {
      for (var n = (from / every).ceil(); n * every <= to; n++) {
        final at = n * every;
        final x = lateral(n, at);
        if (x.isNaN) continue;
        final p = _onGround(at, x);
        if (p.s > view || p.z < 1.2 || _outside([p], 2.5)) continue;
        out.add(
          _Thing([p], () {
            painted?.feet.add((p.x, p.z, p.height));
            paint(n, p);
          }, room: room),
        );
        if (light) {
          final side = x < 0 ? -1 : 1;
          ground.add(
            _Ground(
              math.max(0, p.s - 4),
              () => _paintPatch(
                canvas,
                at,
                x - side * 1.4,
                4.5,
                4.5,
                const Color(0x24FFD28A),
              ),
            ),
          );
        }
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
          light: true,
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
