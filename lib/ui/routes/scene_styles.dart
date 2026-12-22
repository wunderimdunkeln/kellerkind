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
    final heading = scenery.headingAt(distance.value);
    for (
      var i = ((heading - half) / step).floor();
      i <= ((heading + half) / step).ceil();
      i++
    ) {
      if (scenery.random(i, 320) < 0.35) continue;
      final x = _centerX + _focal * (i * step - heading);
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
      final p = _between(near, far, n * every);
      final f = (p.at - near.at) / (far.at - near.at);
      Offset at(double across) {
        final x = inner.$1 + (outer.$1 - inner.$1) * across;
        final low = inner.$2 + (inner.$3 - inner.$2) * f;
        final high = outer.$2 + (outer.$3 - outer.$2) * f;
        return Offset(_x(p, x), _y(p, low + (high - low) * across));
      }

      var across = scenery.random(seed, 261) * 0.5;
      final start = at(across);
      path.moveTo(start.dx, start.dy);
      final size = (start - at(across + 0.1)).distance;
      for (var k = 0; k < 4; k++) {
        across += 0.05 + 0.08 * scenery.random(seed + k, 262);
        final q = at(across);
        path.lineTo(
          q.dx + size * 1.2 * (scenery.random(seed + k, 263) - 0.5),
          q.dy + size * 0.5 * (scenery.random(seed + k, 264) - 0.5),
        );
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

  /// Half the width of the road; pieces of its edge have broken off.
  double _edge(double at, int side) {
    const every = 0.8;
    final i = (at / every).floor(), f = at / every - i;
    double broken(int n) {
      final v = scenery.random(n, 270 + side);
      // Now and then a whole piece is missing.
      final gone = scenery.random(n ~/ 4, 274 + side) > 0.74;
      return 0.2 * v + (gone ? 0.45 : 0);
    }

    return RouteScenePainter._roadHalf +
        0.1 -
        (broken(i) * (1 - f) + broken(i + 1) * f);
  }

  void _paintBrokenRoad(
    Canvas canvas,
    _Slice near,
    _Slice far,
    List<_Slice> slices,
  ) {
    // The broken edge is finer than the slices.
    final fine = near.s < 30 ? 0.4 : (near.s < 90 ? 1.25 : 1000.0);
    final steps = math.max(1, ((far.at - near.at) / fine).round());
    final left = <Offset>[], right = <Offset>[];
    for (var k = 0; k <= steps; k++) {
      final p = _between(near, far, near.at + (far.at - near.at) * k / steps);
      final low = k == 0 ? 1.5 : 0.0;
      left.add(Offset(_x(p, -_edge(p.at, -1)), _y(p, 0) + low));
      right.add(Offset(_x(p, _edge(p.at, 1)), _y(p, 0) + low));
    }
    _path
      ..reset()
      ..addPolygon([...left, ...right.reversed], true);
    canvas.drawPath(_path, _paint..color = _fog(_look.road, far.s));
    if (near.s > 220) return;
    final edges = Path()
      ..addPolygon(left, false)
      ..addPolygon(right, false);
    canvas.drawPath(
      edges,
      _stroke
        ..color = _inkColor(near.s)
        ..strokeWidth = _inkWidth(near.s) * 0.9,
    );
    if (near.s > 110) return;

    // What begins behind the rider still reaches into the picture.
    final from = identical(near, slices.first) ? near.at - 8 : near.at;
    Offset on(double at, double x) {
      final a = math.max(at, slices.first.at);
      final i = RouteScenePainter._sliceAt(slices, a);
      final p = _between(slices[i], slices[i + 1], a);
      return Offset(_x(p, x), _y(p, 0));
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
        draw(n * every, (scenery.random(seed, 281) - 0.5) * 5, seed);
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

    // Mended places, a little darker or lighter than the rest.
    places(9, 0.5, 1, (at, x, seed) {
      final patch = ragged(at, x, 1.6 + some(seed, 20), 0.9, seed);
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
      final hole = ragged(at, x, wide * 0.9, wide, seed);
      _path
        ..reset()
        ..addPolygon(hole, true);
      canvas.drawPath(
        _path,
        _paint..color = _fog(Color.lerp(_look.road, _look.ink, 0.55)!, s),
      );
      final center = on(at + wide * 0.75, x);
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
        if (y.abs() > 2.7) break;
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
    'E': [
      [(1, 1), (0, 1), (0, 0), (1, 0)],
      [(0, 0.5), (0.8, 0.5)],
    ],
    'H': [
      [(0, 0), (0, 1)],
      [(1, 0), (1, 1)],
      [(0, 0.5), (1, 0.5)],
    ],
    'L': [
      [(0, 1), (0, 0), (0.9, 0)],
    ],
    'O': [
      [(0.5, 0), (0, 0.3), (0, 0.7), (0.5, 1), (1, 0.7), (1, 0.3), (0.5, 0)],
    ],
    'P': [
      [(0, 0), (0, 1), (0.9, 0.9), (0.9, 0.55), (0, 0.45)],
    ],
    'S': [
      [(1, 0.9), (0.3, 1), (0, 0.75), (1, 0.3), (0.7, 0), (0, 0.1)],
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
      final text = _cheers[(scenery.random(n, 290) * 3.99).floor()];
      final wide = 4.4 / text.length;
      final path = Path();
      for (var i = 0; i < text.length; i++) {
        final slip = 0.5 * (scenery.random(n * 9 + i, 291) - 0.5);
        for (final line
            in _letters[text[i]] ?? const <List<(double, double)>>[]) {
          path.addPolygon([
            for (final (x, y) in line)
              on(n * every + slip + y * long, -2.2 + (i + x * 0.72) * wide),
          ], false);
        }
      }
      final a = on(n * every, 0), b = on(n * every, 0.13);
      canvas.drawPath(
        path,
        _stroke
          ..color = _fog(_look.line, s).withValues(alpha: 0.62)
          ..strokeWidth = math.max(_unit, (b - a).distance),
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
        final p = _between(near, far, n * 0.9);
        if (p.s < 3) continue;
        final x = side * (3.25 + 2.6 * scenery.random(seed, 301));
        final h = 0.18 + 0.3 * scenery.random(seed, 302);
        for (var k = -1; k <= 1; k++) {
          path
            ..moveTo(_x(p, x + k * 0.06), _y(p, 0))
            ..lineTo(
              _x(p, x + k * (0.16 + 0.1 * scenery.random(seed + k, 303))),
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

  /// Shutters, cornices and places where the plaster has come off.
  void _paintFacade(
    Canvas canvas,
    Offset Function(double u, double v) on,
    int floors,
    int columns,
    double s,
    int seed,
  ) {
    canvas.drawPath(
      _path,
      _stroke
        ..color = _inkColor(s)
        ..strokeWidth = _inkWidth(s) * 0.6,
    );
    final shutters = Path();
    for (var f = 0; f < floors; f++) {
      final v0 = (f + 0.25) / floors, v1 = (f + 0.8) / floors;
      for (var c = 0; c < columns; c++) {
        for (final (a, b) in const [(0.23, 0.36), (0.64, 0.77)]) {
          if (scenery.random(seed + f * 31 + c * 7 + (a * 9).round(), 310) <
              0.2) {
            continue;
          }
          shutters.addPolygon([
            on((c + a) / columns, v0),
            on((c + b) / columns, v0),
            on((c + b) / columns, v1),
            on((c + a) / columns, v1),
          ], true);
        }
      }
    }
    canvas.drawPath(shutters, _paint..color = _fog(_look.slateRoof.$1, s));
    // Dirt rising from the ground.
    _path
      ..reset()
      ..addPolygon([
        on(0, 0),
        on(1, 0),
        for (var k = 6; k >= 0; k--)
          on(k / 6, (0.25 + 0.35 * scenery.random(seed + k, 311)) / floors),
      ], true);
    canvas.drawPath(
      _path,
      _paint..color = _look.ink!.withValues(alpha: s > 60 ? 0.1 : 0.17),
    );
    for (var k = 0; k < 3; k++) {
      final u = 0.08 + 0.84 * scenery.random(seed + k, 312);
      final v = 0.1 + 0.85 * scenery.random(seed + k, 313);
      final crack = [
        on(u, v),
        on(u + 0.02, v - 0.25 / floors),
        on(u - 0.01, v - 0.45 / floors),
        on(u + 0.02, v - 0.7 / floors),
      ];
      _ink(canvas, crack, s, seed + 70 + k * 5, close: false, width: 0.5);
    }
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

  void _groundShadow(Canvas canvas, _Slice p, double x, double base, double r) {
    final m = _focal / p.z;
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(_x(p, x + r * 0.35), _y(p, base)),
        width: 2.4 * r * m,
        height: math.max(1, 0.35 * r * m),
      ),
      _paint..color = _look.ink!.withValues(alpha: 0.22),
    );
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
      _groundShadow(canvas, p, x, base, h * 0.28);
      final w = h * 0.028;
      final trunk = [
        at(-w * 2.2, -0.15),
        at(-w - lean * 0.3, h * 0.25),
        at(lean * 0.5 - w, h * 0.42),
        at(lean - h * 0.16, h * 0.62),
        at(lean * 0.6, h * 0.47),
        at(lean + h * 0.14, h * 0.64),
        at(lean * 0.5 + w, h * 0.38),
        at(w - lean * 0.3, h * 0.22),
        at(w * 2.2, -0.15),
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
      _groundShadow(canvas, p, x, base, w * 1.3);
      _box(
        canvas,
        p,
        x,
        h * 0.014,
        base - 0.1,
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

  /// Telegraph poles on the left with sagging wires, and a milestone every
  /// kilometre on the right.
  void _paintPoles(
    Canvas canvas,
    _Slice near,
    _Slice far,
    List<_Slice> slices,
  ) {
    const every = 40.0, x = -RouteScenePainter._roadHalf - 2.2, height = 7.5;
    for (var n = (far.at / every).ceil() - 1; n * every >= near.at; n--) {
      final p = _between(near, far, n * every);
      if (p.s < 5) continue;
      // Poles never stand quite straight.
      final lean = (scenery.random(n, 230) - 0.5) * 0.7;
      final next = (n + 1) * every;
      if (next < slices.last.at) {
        final i = RouteScenePainter._sliceAt(slices, next);
        final q = _between(slices[i], slices[i + 1], next);
        final nextLean = (scenery.random(n + 1, 230) - 0.5) * 0.7;
        final wires = Path();
        for (final arm in const [-0.7, 0.0, 0.7]) {
          final a = Offset(_x(p, x + lean + arm), _y(p, height - 0.5));
          final b = Offset(_x(q, x + nextLean + arm), _y(q, height - 0.5));
          final sag = 0.9 * _focal * 2 / (p.z + q.z);
          wires
            ..moveTo(a.dx, a.dy)
            ..quadraticBezierTo(
              (a.dx + b.dx) / 2,
              (a.dy + b.dy) / 2 + sag,
              b.dx,
              b.dy,
            );
        }
        canvas.drawPath(
          wires,
          _stroke
            ..color = _inkColor(p.s)
            ..strokeWidth = math.max(0.8, _inkWidth(p.s) * 0.5),
        );
      }
      final pole = [
        Offset(_x(p, x - 0.12), _y(p, 0)),
        Offset(_x(p, x + lean - 0.08), _y(p, height)),
        Offset(_x(p, x + lean + 0.08), _y(p, height)),
        Offset(_x(p, x + 0.12), _y(p, 0)),
      ];
      _path
        ..reset()
        ..addPolygon(pole, true)
        ..addPolygon([
          Offset(_x(p, x + lean - 0.9), _y(p, height - 0.55)),
          Offset(_x(p, x + lean - 0.9), _y(p, height - 0.7)),
          Offset(_x(p, x + lean + 0.9), _y(p, height - 0.7)),
          Offset(_x(p, x + lean + 0.9), _y(p, height - 0.55)),
        ], true);
      canvas.drawPath(_path, _paint..color = _fog(_look.post, p.s));
      _ink(canvas, pole, p.s, n * 4, width: 0.7);
    }
    for (var km = (far.at / 1000).ceil() - 1; km * 1000 >= near.at; km--) {
      final p = _between(near, far, km * 1000);
      if (km == 0 || p.s < 3 || p.s > 200) continue;
      const lateral = RouteScenePainter._roadHalf + 1.2;
      final stone = RRect.fromRectAndCorners(
        Rect.fromLTRB(
          _x(p, lateral - 0.3),
          _y(p, 0.95),
          _x(p, lateral + 0.3),
          _y(p, 0),
        ),
        topLeft: Radius.circular(0.3 * _focal / p.z),
        topRight: Radius.circular(0.3 * _focal / p.z),
      );
      canvas.drawRRect(stone, _paint..color = _fog(_look.haze, p.s));
      canvas.save();
      canvas.clipRRect(stone);
      _box(
        canvas,
        p,
        lateral,
        0.3,
        0.6,
        1,
        _paint.color = _fog(_look.postMark, p.s),
      );
      canvas.restore();
      canvas.drawRRect(
        stone,
        _stroke
          ..color = _inkColor(p.s)
          ..strokeWidth = _inkWidth(p.s),
      );
    }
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
            _focal * ((i + scenery.random(at, 240)) * step - heading);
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
      _centerX + _focal * away,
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
  void _paintHeadlight(Canvas canvas, Size size, List<_Slice> slices) {
    // From behind, the light still shines ahead of the bike.
    final ahead =
        14 +
        (camera == RouteCamera.thirdPerson ? RouteScenePainter._behind : 0);
    final aim =
        slices[RouteScenePainter._sliceAt(slices, slices.first.at + ahead)];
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

  /// Street lamps where people live, on alternating sides.
  void _paintLamps(
    Canvas canvas,
    _Slice near,
    _Slice far,
    bool Function(int side) town,
  ) {
    const every = 35.0, height = 6.0;
    for (var n = (far.at / every).ceil() - 1; n * every >= near.at; n--) {
      final side = n.isEven ? 1 : -1;
      final p = _between(near, far, n * every);
      if (p.s < 6 || !town(side)) continue;
      final x = side * (RouteScenePainter._roadHalf + 1.6);
      final lamp = Offset(_x(p, x - side * 1.4), _y(p, height - 0.1));
      final m = _focal / p.z;
      // Light on the ground, the pole with its arm, then the lamp.
      final pool = Rect.fromCenter(
        center: Offset(lamp.dx, _y(p, 0)),
        width: 9 * m,
        height: math.max(1, 9 * m * 2.4 / p.z),
      );
      // Close by, the nearer ground would cut it off, so it fades out.
      final fade = ((p.s - 15) / 25).clamp(0.0, 1.0);
      canvas.drawOval(
        pool,
        _paint..color = const Color(0xFFFFD28A).withValues(alpha: 0.14 * fade),
      );
      _box(canvas, p, x, 0.06, 0, height, _fog(_look.post, p.s));
      _box(
        canvas,
        p,
        x - side * 0.7,
        0.75,
        height - 0.1,
        height,
        _fog(_look.post, p.s),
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
}
