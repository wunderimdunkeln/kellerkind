/// What only the drawn (Belleville) and the night theme put into the scene.
part of 'route_scene.dart';

extension _SceneStyles on RouteScenePainter {
  // ---- Drawn with ink ----

  /// Further away, outlines would only clutter the picture.
  static const _inkView = 260.0;

  static final Paint _stroke = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  Color _inkColor(double s) => _fog(_look.ink!, s);

  double _inkWidth(double s) => _unit * (62 / (s + 14)).clamp(0.8, 3.6);

  /// Goes over the edges of a shape with a loose hand: every line is bent a
  /// little and runs past the corner. [seed] keeps it the same in each frame.
  void _ink(
    Canvas canvas,
    List<Offset> points,
    double s,
    int seed, {
    bool close = true,
    double width = 1,
  }) {
    if (!_look.drawn || s > _inkView) return;
    final path = Path();
    final over = 5 * _unit;
    for (var i = 0; i < (close ? points.length : points.length - 1); i++) {
      final a = points[i], b = points[(i + 1) % points.length];
      final along = b - a;
      final length = along.distance;
      if (length < 1.5) continue;
      final dir = along / length;
      final past = math.min(length * 0.04, over);
      final bend =
          (scenery.random(seed + i, 200) - 0.5) *
          math.min(length * 0.05, 14 * _unit);
      final mid = (a + b) / 2 + Offset(-dir.dy, dir.dx) * bend;
      final from = a - dir * past, to = b + dir * past;
      path
        ..moveTo(from.dx, from.dy)
        ..quadraticBezierTo(mid.dx, mid.dy, to.dx, to.dy);
    }
    canvas.drawPath(
      path,
      _stroke
        ..color = _inkColor(s)
        ..strokeWidth = _inkWidth(s) * width,
    );
  }

  /// Round shapes that melt into one with a single outline around them all:
  /// the ink lies below as slightly larger circles.
  void _blobs(Canvas canvas, List<Rect> blobs, Color color, double s) {
    if (s <= _inkView) {
      final w = _inkWidth(s);
      _path.reset();
      for (final b in blobs) {
        _path.addOval(b.inflate(w));
      }
      canvas.drawPath(_path, _paint..color = _inkColor(s));
    }
    _path.reset();
    for (final b in blobs) {
      _path.addOval(b);
    }
    canvas.drawPath(_path, _paint..color = _fog(color, s));
  }

  /// The hills in the last filled [_path]: lit from above, with their contour
  /// and a few strokes down the slopes.
  void _inkRidge(Canvas canvas, Size size, Color fill) {
    final ridge = Path.from(_path);
    final low = _horizon + 1080 * _unit * 0.05;
    final top = math.min(ridge.getBounds().top, low - 1);
    canvas.drawPath(
      ridge,
      Paint()
        ..shader = ui.Gradient.linear(Offset(0, top), Offset(0, low), [
          Color.lerp(fill, const Color(0xFFF3DF9F), 0.45)!,
          fill,
        ]),
    );
    canvas.drawPath(
      ridge,
      _stroke
        ..color = Color.lerp(fill, _look.ink, 0.6)!
        ..strokeWidth = 1.8 * _unit,
    );
    canvas.save();
    canvas.clipPath(ridge);
    // They turn with the road, as the hills do.
    final folds = Path();
    const step = 0.05;
    final half = math.atan(size.width / 2 / _focal) + step;
    final heading = _heading;
    for (
      var i = ((heading - half) / step).floor();
      i <= ((heading + half) / step).ceil();
      i++
    ) {
      if (scenery.random(i, 320) < 0.35) continue;
      final x =
          _centerX + _focal * math.tan((i * step - heading).clamp(-1.5, 1.5));
      final y = top + (low - top) * (0.1 + 0.75 * scenery.random(i, 321));
      final long = 1080 * _unit * (0.02 + 0.05 * scenery.random(i, 322));
      final slant = scenery.random(i, 323) < 0.5 ? -1.6 : 1.6;
      folds
        ..moveTo(x, y)
        ..quadraticBezierTo(
          x + slant * long * 0.3,
          y + long * 0.65,
          x + slant * long,
          y + long,
        );
    }
    canvas.drawPath(
      folds,
      _stroke
        ..color = Color.lerp(fill, _look.ink, 0.35)!
        ..strokeWidth = 1.3 * _unit,
    );
    canvas.restore();
  }

  /// Steep banks are bare ochre rock.
  Color _slopeColor(Land land, bool alt, double slope) {
    final color = _landColor(land, alt);
    if (!_look.drawn || land == Land.water || land == Land.ice) return color;
    return Color.lerp(
      color,
      _landColor(Land.rock, alt),
      ((slope.abs() - 0.25) / 0.35).clamp(0.0, 1.0),
    )!;
  }

  /// Cracks and folds on a slope between two cross sections. Each edge is
  /// given as distance beside the road and height at both sections.
  void _inkSlope(
    Canvas canvas,
    _Slice near,
    _Slice far,
    (double, double, double) inner,
    (double, double, double) outer,
  ) {
    final steep =
        ((outer.$2 - inner.$2) / (outer.$1 - inner.$1).abs()).abs() > 0.3;
    final path = Path();
    const every = 5.0;
    for (var n = (far.at / every).ceil() - 1; n * every >= near.at; n--) {
      final seed = n * 7 + inner.$1.round() * 31;
      if (scenery.random(seed, 260) > (steep ? 0.75 : 0.22)) continue;
      final p = _pointAt(n * every);
      if (p.beside(inner.$1).z < 1) continue;
      Offset at(double across, [double along = 0]) {
        final p = _pointAt(n * every + along);
        final f = (p.at - near.at) / (far.at - near.at);
        final x = inner.$1 + (outer.$1 - inner.$1) * across;
        final low = inner.$2 + (inner.$3 - inner.$2) * f;
        final high = outer.$2 + (outer.$3 - outer.$2) * f;
        final q = p.beside(x, low + (high - low) * across);
        return Offset(_x(q, 0), _y(q, 0));
      }

      var across = scenery.random(seed, 261) * 0.5;
      final start = at(across);
      path.moveTo(start.dx, start.dy);
      final wide = 0.12 * (outer.$1 - inner.$1).abs();
      for (var k = 0; k < 4; k++) {
        across += 0.05 + 0.08 * scenery.random(seed + k, 262);
        final q = at(across, wide * (scenery.random(seed + k, 263) - 0.5));
        path.lineTo(q.dx, q.dy);
      }
    }
    canvas.drawPath(
      path,
      _stroke
        ..color = _inkColor(near.s + 20).withValues(alpha: steep ? 0.7 : 0.4)
        ..strokeWidth = _inkWidth(near.s) * 0.6,
    );
  }

  // ---- The broken road ----

  static const _edgeEvery = 0.8;

  /// Half the width of the road; pieces of its edge have broken off. With
  /// [rough] at 0 it is as wide as on average.
  double _edge(double at, int side, double rough) {
    const every = _edgeEvery;
    final i = (at / every).floor(), f = at / every - i;
    double broken(int n) {
      final v = scenery.random(n, 270 + side);
      // Now and then a whole piece is missing.
      final gone = scenery.random(n ~/ 4, 274 + side) > 0.74;
      return 0.2 * v + (gone ? 0.45 : 0);
    }

    final gone = rough == 0 ? 0.0 : broken(i) * (1 - f) + broken(i + 1) * f;
    return _roadHalf(at) + 0.1 - (0.22 + (gone - 0.22) * rough);
  }

  void _paintBrokenRoad(Canvas canvas, _Slice near, _Slice far) {
    final half = _roadHalf(near.at);
    // The broken edge has corners at fixed places. Were they moved with the
    // slices, it would creep along the road. Far away it melts into a line.
    const every = _edgeEvery;
    final left = <_Slice>[], right = <_Slice>[];
    void add(double at) {
      final p = _pointAt(at);
      final rough = ((170 - p.s) / 60).clamp(0.0, 1.0);
      left.add(p.beside(-_edge(at, -1, rough)));
      right.add(p.beside(_edge(at, 1, rough)));
    }

    add(near.at);
    if (near.s < 180) {
      for (
        var n = (near.at / every).floor() + 1;
        n * every < far.at - 0.01;
        n++
      ) {
        if (n * every > near.at + 0.01) add(n * every);
      }
    }
    add(far.at);
    _fillFace(canvas, [
      ...left,
      ...right.reversed,
    ], _fog(_look.road, math.max(near.s, far.s)));
    if (near.s > 220) return;
    final edges = Path();
    for (final edge in [left, right]) {
      for (var k = 1; k < edge.length; k++) {
        if (edge[k - 1].z < RouteScenePainter._near ||
            edge[k].z < RouteScenePainter._near) {
          continue;
        }
        edges.addPolygon([
          for (final p in [edge[k - 1], edge[k]]) Offset(_x(p, 0), _y(p, 0)),
        ], false);
      }
    }
    canvas.drawPath(
      edges,
      _stroke
        ..color = _inkColor(near.s)
        ..strokeWidth = _inkWidth(near.s) * 0.9,
    );
    if (near.s > 110) return;

    final from = near.at;
    Offset on(double at, double x) {
      final p = _pointAt(at).beside(x);
      return Offset(_x(p, 0), _y(p, 0));
    }

    /// Calls [draw] for a random share of the places every [every] metres.
    void places(
      double every,
      double share,
      int purpose,
      void Function(double at, double x, int seed) draw,
    ) {
      for (var n = (far.at / every).ceil() - 1; n * every >= from; n--) {
        final seed = n * 11 + purpose * 1000;
        if (scenery.random(seed, 280) > share) continue;
        draw(
          n * every,
          (scenery.random(seed, 281) - 0.5) * (2 * half - 1),
          seed,
        );
      }
    }

    final s = near.s;
    double some(int seed, int k) => scenery.random(seed + k, 282) - 0.5;
    List<Offset> ragged(double at, double x, double long, double wide, int n) =>
        [
          for (var k = 0; k < 9; k++)
            () {
              final a = k / 9 * 2 * math.pi;
              final r = 0.8 + 0.5 * some(n, k);
              return on(
                at + long * (1 + math.cos(a) * r),
                x + wide * math.sin(a) * r,
              );
            }(),
        ];

    // Patches and holes stay on the road, also on a narrow one.
    double inside(double x) => x.clamp(1.1 - half, half - 1.1);
    // Mended places, a little darker or lighter than the rest.
    places(9, 0.5, 1, (at, x, seed) {
      final patch = ragged(at, inside(x), 1.6 + some(seed, 20), 0.9, seed);
      _path
        ..reset()
        ..addPolygon(patch, true);
      canvas.drawPath(
        _path,
        _paint
          ..color = _fog(
            Color.lerp(
              _look.road,
              seed.isEven ? _look.trunk : _look.line,
              0.1,
            )!,
            s,
          ),
      );
    });
    // Sand and pebbles.
    final dots = <Offset>[];
    if (s < 45) {
      places(0.09, 0.9, 2, (at, x, seed) => dots.add(on(at, x * 1.15)));
      canvas.drawPoints(
        ui.PointMode.points,
        dots,
        _stroke
          ..color = Color.lerp(_look.road, _look.ink, 0.42)!
          ..strokeWidth = _unit * (34 / (s + 5)).clamp(1.2, 4.0),
      );
    }
    // Potholes: dark, with a lit rim on the far side.
    places(6, 0.55, 3, (at, x, seed) {
      final wide = 0.45 + 0.35 * scenery.random(seed, 283);
      final hole = ragged(at, inside(x), wide * 0.9, wide, seed);
      _path
        ..reset()
        ..addPolygon(hole, true);
      canvas.drawPath(
        _path,
        _paint..color = _fog(Color.lerp(_look.road, _look.ink, 0.55)!, s),
      );
      final center = on(at + wide * 0.75, inside(x));
      _path
        ..reset()
        ..addPolygon([
          for (final h in hole) Offset.lerp(center, h, 0.66)!,
        ], true);
      canvas.drawPath(
        _path,
        _paint..color = _fog(Color.lerp(_look.road, _look.ink, 0.3)!, s),
      );
      _ink(canvas, hole, s, seed, width: 0.8);
    });
    // Cracks with branches.
    final cracks = Path();
    places(1.5, 0.66, 4, (at, x, seed) {
      final across = scenery.random(seed, 284) < 0.55;
      final dir = some(seed, 30) < 0 ? -1.0 : 1.0;
      var a = at, y = x;
      final start = on(a, y);
      cracks.moveTo(start.dx, start.dy);
      for (var k = 0; k < 6; k++) {
        a += across ? 0.55 * some(seed, k) + 0.12 : 0.6 + 0.4 * some(seed, k);
        y += across ? dir * (0.3 + 0.2 * some(seed, k + 9)) : some(seed, k + 9);
        if (y.abs() > half - 0.3) break;
        final q = on(a, y);
        cracks.lineTo(q.dx, q.dy);
        if (k == 2 || k == 4) {
          final b = on(
            a + 0.5 + some(seed, k + 40),
            y + 0.9 * some(seed, k + 50),
          );
          cracks
            ..lineTo(b.dx, b.dy)
            ..moveTo(q.dx, q.dy);
        }
      }
    });
    canvas.drawPath(
      cracks,
      _stroke
        ..color = _inkColor(s + 15)
        ..strokeWidth = _inkWidth(s) * 0.62,
    );
    _paintChalk(canvas, from, far.at, on, s);
  }

  /// Strokes of the letters, 0..1 from the left and from the foot.
  static const Map<String, List<List<(double, double)>>> _letters = {
    '-': [
      [(0.1, 0.45), (0.8, 0.45)],
    ],
    'A': [
      [(0, 0), (0.5, 1), (1, 0)],
      [(0.2, 0.4), (0.8, 0.4)],
    ],
    'B': [
      [(0, 0), (0, 1), (0.8, 0.9), (0.8, 0.6), (0, 0.5)],
      [(0, 0.5), (1, 0.4), (0.9, 0.05), (0, 0)],
    ],
    'C': [
      [(1, 0.9), (0.3, 1), (0, 0.6), (0.2, 0.05), (1, 0.1)],
    ],
    'D': [
      [(0, 0), (0, 1), (0.7, 0.9), (1, 0.5), (0.7, 0.1), (0, 0)],
    ],
    'E': [
      [(1, 1), (0, 1), (0, 0), (1, 0)],
      [(0, 0.5), (0.8, 0.5)],
    ],
    'F': [
      [(1, 1), (0, 1), (0, 0)],
      [(0, 0.5), (0.8, 0.5)],
    ],
    'G': [
      [
        (1, 0.9),
        (0.3, 1),
        (0, 0.6),
        (0.2, 0.05),
        (1, 0.1),
        (1, 0.45),
        (0.6, 0.45),
      ],
    ],
    'H': [
      [(0, 0), (0, 1)],
      [(1, 0), (1, 1)],
      [(0, 0.5), (1, 0.5)],
    ],
    'I': [
      [(0.5, 0), (0.5, 1)],
    ],
    'L': [
      [(0, 1), (0, 0), (0.9, 0)],
    ],
    'M': [
      [(0, 0), (0, 1), (0.5, 0.4), (1, 1), (1, 0)],
    ],
    'N': [
      [(0, 0), (0, 1), (1, 0), (1, 1)],
    ],
    'O': [
      [(0.5, 0), (0, 0.3), (0, 0.7), (0.5, 1), (1, 0.7), (1, 0.3), (0.5, 0)],
    ],
    'P': [
      [(0, 0), (0, 1), (0.9, 0.9), (0.9, 0.55), (0, 0.45)],
    ],
    'R': [
      [(0, 0), (0, 1), (0.9, 0.9), (0.9, 0.55), (0, 0.45), (1, 0)],
    ],
    'S': [
      [(1, 0.9), (0.3, 1), (0, 0.75), (1, 0.3), (0.7, 0), (0, 0.1)],
    ],
    'T': [
      [(0, 1), (1, 1)],
      [(0.5, 1), (0.5, 0)],
    ],
    'U': [
      [(0, 1), (0, 0.25), (0.5, 0), (1, 0.25), (1, 1)],
    ],
    'V': [
      [(0, 1), (0.5, 0), (1, 1)],
    ],
    'Y': [
      [(0, 1), (0.5, 0.5), (1, 1)],
      [(0.5, 0.5), (0.5, 0)],
    ],
    'Z': [
      [(0, 1), (1, 1), (0, 0), (1, 0)],
    ],
  };
  static const _cheers = ['ALLEZ', 'HOP HOP', 'VAS-Y', 'ALLEZ'];

  /// What the fans wrote on the road, half worn off.
  void _paintChalk(
    Canvas canvas,
    double from,
    double to,
    Offset Function(double at, double x) on,
    double s,
  ) {
    const every = 90.0, long = 3.2;
    for (var n = (to / every).ceil() - 1; n * every >= from; n--) {
      // Away from the seam of two slices: the nearer one would cover the feet
      // of the letters.
      final start = n * every + 0.9;
      final text = _cheers[(scenery.random(n, 290) * 3.99).floor()];
      // As wide as the road allows.
      final half = _roadHalf(n * every) - 0.8;
      final wide = 2 * half / text.length;
      final path = Path();
      for (var i = 0; i < text.length; i++) {
        final slip = 0.5 * (scenery.random(n * 9 + i, 291) - 0.5);
        for (final line
            in _letters[text[i]] ?? const <List<(double, double)>>[]) {
          path.addPolygon([
            for (final (x, y) in line)
              on(start + slip + y * long, -half + (i + x * 0.72) * wide),
          ], false);
        }
      }
      final z = math.max(2.5, _pointAt(start + long / 2).z);
      canvas.drawPath(
        path,
        _stroke
          ..color = _fog(_look.line, s).withValues(alpha: 0.62)
          ..strokeWidth = math.max(_unit, 0.13 * _focal / z),
      );
    }
  }

  /// Dry grass beside the road.
  void _paintTufts(Canvas canvas, _Slice near, _Slice far) {
    if (near.s > 90) return;
    final path = Path();
    for (var n = (far.at / 0.9).ceil() - 1; n * 0.9 >= near.at; n--) {
      for (final side in const [-1, 1]) {
        final seed = n * 2 + (side < 0 ? 0 : 1);
        if (scenery.random(seed, 300) > 0.6) continue;
        // Not on a wide road.
        final x = _roadHalf(n * 0.9) + 0.25 + 2.6 * scenery.random(seed, 301);
        final p = _onGround(n * 0.9, side * x);
        if (p.z < 1.5) continue;
        final h = 0.18 + 0.3 * scenery.random(seed, 302);
        for (var k = -1; k <= 1; k++) {
          path
            ..moveTo(_x(p, k * 0.06), _y(p, 0))
            ..lineTo(
              _x(p, k * (0.16 + 0.1 * scenery.random(seed + k, 303))),
              _y(p, h * (k == 0 ? 1 : 0.7)),
            );
        }
      }
    }
    canvas.drawPath(
      path,
      _stroke
        ..color = _fog(_look.leaves.$2, near.s)
        ..strokeWidth = _inkWidth(near.s) * 0.8,
    );
  }

  /// Darker towards the corners, like an old print.
  void _paintVignette(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          radius: 0.95,
          colors: [
            _look.ink!.withValues(alpha: 0),
            _look.ink!.withValues(alpha: 0),
            _look.ink!.withValues(alpha: 0.26),
          ],
          stops: const [0, 0.5, 1],
        ).createShader(rect),
    );
  }

  /// A round patch on the ground, such as a shadow. It lies on the ground with
  /// all of its rim, so it stays in place when the eyes come closer.
  void _paintPatch(
    Canvas canvas,
    double at,
    double lateral,
    double along,
    double across,
    Color color,
  ) {
    final plan = scenery.plan;
    final (n, e) = plan.placeAt(at, lateral);
    final (dn, de) = plan.forwardAt(at);
    final rim = [
      for (var k = 0; k < 20; k++)
        () {
          final a = along * math.cos(k * math.pi / 10);
          final b = across * math.sin(k * math.pi / 10);
          final place = (n + dn * a - de * b, e + de * a + dn * b);
          final (s, x) = plan.besideAt(place, at);
          return _seen(place, scenery.surfaceAt(s, x));
        }(),
    ];
    painted?.patches.add(_probe(rim));
    final points = _clipped(rim);
    if (points.length < 3) return;
    _path
      ..reset()
      ..addPolygon(points, true);
    canvas.drawPath(_path, _paint..color = color);
  }

  /// A gnarled tree with dry, scrubby leaves.
  void _planeTree(
    Canvas canvas,
    _Slice p,
    double x,
    double base,
    double h, {
    required bool detailed,
  }) {
    final seed = (p.at * 7).round() + (x * 13).round();
    h *= 1.1;
    final lean = (scenery.random(seed, 220) - 0.5) * h * 0.3;
    Offset at(double dx, double dy) => Offset(_x(p, x + dx), _y(p, base + dy));
    final m = _focal / p.z;
    if (detailed) {
      final w = h * 0.028;
      final trunk = [
        at(-w * 2.2, 0),
        at(-w - lean * 0.3, h * 0.25),
        at(lean * 0.5 - w, h * 0.42),
        at(lean - h * 0.16, h * 0.62),
        at(lean * 0.6, h * 0.47),
        at(lean + h * 0.14, h * 0.64),
        at(lean * 0.5 + w, h * 0.38),
        at(w - lean * 0.3, h * 0.22),
        at(w * 2.2, 0),
      ];
      _path
        ..reset()
        ..addPolygon(trunk, true);
      canvas.drawPath(_path, _paint..color = _fog(_look.leafTrunk, p.s));
      _ink(canvas, trunk, p.s, seed);
    }
    // Many small tufts of leaves instead of one smooth crown.
    final count = detailed ? 13 : 6;
    final tufts = <Rect>[];
    for (var k = 0; k < count; k++) {
      final angle = k * 2.4, far = math.sqrt((k + 0.5) / count);
      final size =
          (detailed ? 0.085 : 0.12) + 0.045 * scenery.random(seed + k, 221);
      tufts.add(
        Rect.fromCenter(
          center: at(
            lean + math.cos(angle) * far * h * 0.24,
            h * (0.73 + math.sin(angle) * far * 0.19),
          ),
          width: 2.3 * size * h * m,
          height: 1.7 * size * h * m,
        ),
      );
    }
    _blobs(canvas, tufts, _look.leaves.$2, p.s);
    // The sun is on the upper left of every tuft.
    _path.reset();
    for (final t in tufts) {
      _path.addOval(
        Rect.fromCenter(
          center: t.center + Offset(-t.width * 0.12, -t.height * 0.16),
          width: t.width * 0.72,
          height: t.height * 0.62,
        ),
      );
    }
    canvas.drawPath(_path, _paint..color = _fog(_look.leaves.$1, p.s));
    if (!detailed) return;
    // Loose strokes for the leaves.
    final leaves = Path();
    for (final (k, t) in tufts.indexed) {
      for (var j = 0; j < 3; j++) {
        final c =
            t.center +
            Offset(
              t.width * (scenery.random(seed + k * 3 + j, 222) - 0.5) * 0.9,
              t.height * (scenery.random(seed + k * 3 + j, 223) - 0.3) * 0.9,
            );
        leaves
          ..moveTo(c.dx - t.width * 0.12, c.dy)
          ..quadraticBezierTo(
            c.dx,
            c.dy + t.height * 0.2,
            c.dx + t.width * 0.12,
            c.dy - t.height * 0.04,
          );
      }
    }
    canvas.drawPath(
      leaves,
      _stroke
        ..color = _inkColor(p.s + 10)
        ..strokeWidth = _inkWidth(p.s) * 0.55,
    );
  }

  /// A narrow, ragged conifer bent by the wind.
  void _poplar(
    Canvas canvas,
    _Slice p,
    double x,
    double base,
    double h, {
    required bool detailed,
  }) {
    final seed = (p.at * 7).round() + (x * 13).round();
    h *= 1.25;
    final w = h * 0.13, lean = (scenery.random(seed, 220) - 0.35) * h * 0.16;
    Offset at(double dx, double dy) => Offset(_x(p, x + dx), _y(p, base + dy));
    if (detailed) {
      _box(
        canvas,
        p,
        x,
        h * 0.014,
        base,
        base + h * 0.16,
        _fog(_look.trunk, p.s),
      );
    }
    final tiers = detailed ? 8 : 4;
    // From the foot to the top, jagged like branches.
    List<Offset> side(double k) => [
      for (var i = 0; i < tiers; i++) ...[
        for (final (out, up) in const [(1.0, 0.0), (0.55, 0.7)])
          () {
            final t = (i + up) / tiers;
            final full = math.sin(math.pi * (0.22 + 0.78 * t)) * 0.75 + 0.25;
            final rough =
                0.8 + 0.4 * scenery.random(seed + i * 2 + (k < 0 ? 0 : 1), 224);
            return at(
              lean * t * t + k * w * full * out * rough * (1 - t * 0.55),
              h * (0.1 + 0.88 * t - (up == 0 ? 0.02 : 0)),
            );
          }(),
      ],
    ];
    final top = at(lean, h);
    final right = side(1);
    final all = [...side(-1), top, ...right.reversed];
    _path
      ..reset()
      ..addPolygon(all, true);
    canvas.drawPath(
      _path,
      _paint..color = _fog(detailed ? _look.conifer.$1 : _look.coniferFar, p.s),
    );
    if (detailed) {
      _path
        ..reset()
        ..addPolygon([...side(0.12), top, ...right.reversed], true);
      canvas.drawPath(_path, _paint..color = _fog(_look.conifer.$2, p.s));
    }
    _ink(canvas, all, p.s, seed, width: 0.8);
  }

  static const _poleEvery = 40.0, _poleHeight = 7.5;

  _Slice _poleAt(int n) {
    final at = n * _poleEvery;
    return _pointAt(at).beside(-_beside(at, 2.2));
  }

  /// Poles never stand quite straight.
  double _poleLean(int n) => (scenery.random(n, 230) - 0.5) * 0.7;

  /// A telegraph pole at [p] with sagging wires to the [next] one.
  void _paintPole(Canvas canvas, int n, _Slice p, _Slice? next) {
    const height = _poleHeight;
    final lean = _poleLean(n);
    if (next != null) {
      final wires = Path();
      for (final arm in const [-0.7, 0.0, 0.7]) {
        final a = p.beside(lean + arm, height - 0.5);
        final b = next.beside(_poleLean(n + 1) + arm, height - 0.5);
        const parts = 10;
        var drawing = false;
        for (var k = 0; k <= parts; k++) {
          final t = k / parts;
          final q = a.mix(b, t);
          // The part behind the eyes is left out.
          if (q.z < RouteScenePainter._near) {
            drawing = false;
            continue;
          }
          final x = _x(q, 0), y = _y(q, -3.6 * t * (1 - t));
          drawing ? wires.lineTo(x, y) : wires.moveTo(x, y);
          drawing = true;
        }
      }
      canvas.drawPath(
        wires,
        _stroke
          ..color = _inkColor(p.s)
          ..strokeWidth = math.max(0.8, _inkWidth(p.s) * 0.5),
      );
    }
    if (p.z < 1.2) return;
    final pole = [
      Offset(_x(p, -0.12), _y(p, 0)),
      Offset(_x(p, lean - 0.08), _y(p, height)),
      Offset(_x(p, lean + 0.08), _y(p, height)),
      Offset(_x(p, 0.12), _y(p, 0)),
    ];
    // The arm lies across the road.
    final left = p.beside(lean - 0.9), right = p.beside(lean + 0.9);
    _path
      ..reset()
      ..addPolygon(pole, true)
      ..addPolygon([
        Offset(_x(left, 0), _y(left, height - 0.55)),
        Offset(_x(left, 0), _y(left, height - 0.7)),
        Offset(_x(right, 0), _y(right, height - 0.7)),
        Offset(_x(right, 0), _y(right, height - 0.55)),
      ], true);
    canvas.drawPath(_path, _paint..color = _fog(_look.post, p.s));
    _ink(canvas, pole, p.s, n * 4, width: 0.7);
  }

  /// A milestone, one every kilometre.
  void _paintMilestone(Canvas canvas, _Slice p) {
    final stone = RRect.fromRectAndCorners(
      Rect.fromLTRB(_x(p, -0.3), _y(p, 0.95), _x(p, 0.3), _y(p, 0)),
      topLeft: Radius.circular(0.3 * _focal / p.z),
      topRight: Radius.circular(0.3 * _focal / p.z),
    );
    canvas.drawRRect(stone, _paint..color = _fog(_look.haze, p.s));
    canvas.save();
    canvas.clipRRect(stone);
    _box(canvas, p, 0, 0.3, 0.6, 1, _fog(_look.postMark, p.s));
    canvas.restore();
    canvas.drawRRect(
      stone,
      _stroke
        ..color = _inkColor(p.s)
        ..strokeWidth = _inkWidth(p.s),
    );
  }

  /// The first row of a forest beside the road: dense scrub with sunlit tops,
  /// [at] gives places along the edge.
  void _paintThicket(
    Canvas canvas,
    int bushes,
    int first,
    int purpose,
    Color color,
    double s,
    Offset Function(double f, double up) at,
  ) {
    const height = RouteScenery.canopyHeight;
    // Three uneven lumps for every tree.
    final lumps = bushes * (s < 150 ? 3 : 1);
    double top(int i) =>
        height - 1.2 + 4.2 * scenery.random(first * 3 + i, purpose);
    final crowns = Path(), light = Path(), contour = Path();
    final start = at(0, 0);
    crowns.moveTo(start.dx, start.dy);
    for (var i = 0; i < lumps; i++) {
      final f0 = i / lumps, f1 = (i + 1) / lumps;
      final h = top(i);
      final a = at(f0, h - 1.6), b = at(f1, h - 1.8);
      final c = at(f0, h + 0.6), d = at(f1, h + 0.4);
      crowns
        ..lineTo(a.dx, a.dy)
        ..cubicTo(c.dx, c.dy, d.dx, d.dy, b.dx, b.dy);
      contour
        ..moveTo(a.dx, a.dy)
        ..cubicTo(c.dx, c.dy, d.dx, d.dy, b.dx, b.dy);
      if (s > 150) continue;
      // The sun is on the crowns; below them loose strokes for the leaves.
      final l0 = at(f0, h - 3.4), l1 = at(f1, h - 3.4);
      final m0 = at(f0, h - 5.2), m1 = at(f1, h - 5.2);
      light
        ..moveTo(a.dx, a.dy)
        ..cubicTo(c.dx, c.dy, d.dx, d.dy, b.dx, b.dy)
        ..lineTo(l1.dx, l1.dy)
        ..cubicTo(m1.dx, m1.dy, m0.dx, m0.dy, l0.dx, l0.dy)
        ..close();
      for (var k = 0; k < 9; k++) {
        final seed = (first * 3 + i) * 11 + k;
        final f = f0 + (f1 - f0) * scenery.random(seed, purpose + 2);
        final up = h * (0.95 - 0.8 * scenery.random(seed, 331));
        final p = at(f, up);
        final wide = (at(f0, up) - at(f1, up)).distance * 0.17;
        final high = (p - at(f, up + 0.35)).distance;
        if (wide < 1) continue;
        contour
          ..moveTo(p.dx - wide, p.dy)
          ..quadraticBezierTo(p.dx, p.dy + high * 2, p.dx + wide, p.dy);
      }
    }
    // A little into the next piece, so no gap shows between them.
    final end = at(1.04, height - 0.5), foot = at(1.04, 0);
    crowns
      ..lineTo(end.dx, end.dy)
      ..lineTo(foot.dx, foot.dy)
      ..close();
    canvas.drawPath(crowns, _paint..color = _fog(color, s));
    canvas.drawPath(
      light,
      _paint..color = _fog(Color.lerp(color, _look.leaves.$1, 0.42)!, s),
    );
    if (s > _inkView) return;
    canvas.drawPath(
      contour,
      _stroke
        ..color = _inkColor(s)
        ..strokeWidth = _inkWidth(s) * 0.8,
    );
  }

  // ---- At night ----

  void _paintNightSky(Canvas canvas, Size size, double heading) {
    const step = 0.03;
    final half = math.atan(size.width / 2 / _focal) + step;
    final faint = <Offset>[], bright = <Offset>[];
    for (
      var i = ((heading - half) / step).floor();
      i <= ((heading + half) / step).ceil();
      i++
    ) {
      for (var k = 0; k < 3; k++) {
        final at = i * 3 + k;
        final x =
            _centerX +
            _focal *
                math.tan(
                  ((i + scenery.random(at, 240)) * step - heading).clamp(
                    -1.5,
                    1.5,
                  ),
                );
        final up = scenery.random(at, 241);
        final star = Offset(x, _horizon - 1080 * _unit * (0.06 + 0.75 * up));
        (scenery.random(at, 242) < 0.2 ? bright : faint).add(star);
      }
    }
    for (final (stars, width, color) in [
      (faint, 1.6, const Color(0x99C9D6F2)),
      (bright, 3.0, const Color(0xFFF3F1E4)),
    ]) {
      canvas.drawPoints(
        ui.PointMode.points,
        stars,
        _stroke
          ..color = color
          ..strokeWidth = width * _unit,
      );
    }
    // The moon stands where the ride begins and comes back with the road.
    final away =
        (scenery.headingAt(0) + 0.3 - heading + math.pi) % (2 * math.pi) -
        math.pi;
    if (away.abs() > half + 0.2) return;
    final moon = Offset(
      _centerX + _focal * math.tan(away),
      _horizon - 1080 * _unit * 0.27,
    );
    final r = 1080 * _unit * 0.045;
    canvas.drawCircle(
      moon,
      r * 5,
      Paint()
        ..shader = ui.Gradient.radial(moon, r * 5, const [
          Color(0x55B9C9EE),
          Color(0x00B9C9EE),
        ]),
    );
    canvas.drawCircle(moon, r, _paint..color = const Color(0xFFF2EBD3));
    _paint.color = const Color(0xFFDDD5BC);
    canvas
      ..drawCircle(moon + Offset(-r * 0.3, -r * 0.2), r * 0.24, _paint)
      ..drawCircle(moon + Offset(r * 0.35, r * 0.25), r * 0.17, _paint)
      ..drawCircle(moon + Offset(-r * 0.1, r * 0.5), r * 0.12, _paint);
  }

  /// The headlight multiplies what it falls on, so colours stay visible.
  void _paintHeadlight(Canvas canvas, double d) {
    // From behind, the light still shines ahead of the bike.
    final ahead =
        14 +
        (camera == RouteCamera.thirdPerson ? RouteScenePainter._behind : 0);
    final aim = _pointAt(d + ahead);
    final center = Offset(_x(aim, 0), _y(aim, 0) + 1080 * _unit * 0.06);
    final radius = 1080 * _unit * 0.42;
    canvas
      ..save()
      ..translate(center.dx, center.dy)
      ..scale(1.45, 1);
    canvas.drawCircle(
      Offset.zero,
      radius,
      Paint()
        ..blendMode = BlendMode.colorDodge
        ..shader = ui.Gradient.radial(
          Offset.zero,
          radius,
          const [
            Color(0xFFBDB4A0),
            Color(0xFFA89F8C),
            Color(0xFF645E54),
            Color(0xFF000000),
          ],
          const [0, 0.3, 0.65, 1],
        ),
    );
    canvas.restore();
  }

  /// A street lamp at night, on the given [side] of the road.
  void _paintLamp(Canvas canvas, _Slice p, int side) {
    const height = 6.0;
    final end = p.beside(-side * 1.4);
    final lamp = Offset(_x(end, 0), _y(end, height - 0.1));
    final m = _focal / p.z;
    _box(canvas, p, 0, 0.06, 0, height, _fog(_look.post, p.s));
    final from = Offset(_x(p, 0), _y(p, height));
    canvas.drawLine(
      from,
      lamp,
      _stroke
        ..color = _fog(_look.post, p.s)
        ..strokeWidth = math.max(_unit, 0.1 * m),
    );
    final glow = math.min(2.6 * m, 150 * _unit);
    canvas.drawCircle(
      lamp,
      glow,
      Paint()
        ..shader = ui.Gradient.radial(lamp, glow, const [
          Color(0x88FFD28A),
          Color(0x00FFD28A),
        ]),
    );
    canvas.drawCircle(
      lamp,
      math.max(1.2 * _unit, 0.2 * m),
      _paint..color = const Color(0xFFFFEBC2),
    );
  }
}
