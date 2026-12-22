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

  double _inkWidth(double s) => _unit * (40 / (s + 9)).clamp(0.7, 3.0);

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

  /// Flat clouds that stay where they are when the road turns.
  void _paintClouds(Canvas canvas, Size size, double heading) {
    const step = 0.42;
    final half = math.atan(size.width / 2 / _focal) + step;
    final light = Color.lerp(_look.haze, const Color(0xFFFFFFFF), 0.3)!;
    for (
      var i = ((heading - half) / step).floor();
      i <= ((heading + half) / step).ceil();
      i++
    ) {
      if (scenery.random(i, 210) < 0.3) continue;
      final w = size.height * (0.10 + 0.12 * scenery.random(i, 211));
      final x =
          _centerX +
          _focal * ((i + 0.6 * scenery.random(i, 212)) * step - heading);
      final y = _horizon - size.height * (0.2 + 0.2 * scenery.random(i, 213));
      final blobs = [
        for (var k = 0; k < 5; k++)
          Rect.fromCenter(
            center: Offset(
              x + (k - 2) * w * 0.42,
              y - w * 0.12 * scenery.random(i * 5 + k, 214),
            ),
            width: w * (0.6 + 0.3 * scenery.random(i * 5 + k, 215)),
            height: w * (k == 0 || k == 4 ? 0.13 : 0.26),
          ),
      ];
      _path.reset();
      for (final b in blobs) {
        _path.addOval(b.inflate(1.4 * _unit));
      }
      canvas.drawPath(
        _path,
        _paint..color = Color.lerp(_look.sky, _look.ink, 0.3)!,
      );
      _path.reset();
      for (final b in blobs) {
        _path.addOval(b);
      }
      canvas.drawPath(_path, _paint..color = light);
    }
  }

  /// The contour of the hills, drawn over the filled [_path].
  void _inkRidge(Canvas canvas, Color fill) => canvas.drawPath(
    _path,
    _stroke
      ..color = Color.lerp(fill, _look.ink, 0.45)!
      ..strokeWidth = 1.6 * _unit,
  );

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
            _look.ink!.withValues(alpha: 0.32),
          ],
          stops: const [0, 0.5, 1],
        ).createShader(rect),
    );
  }

  /// A crooked plane tree with a bare, spotted trunk and a round crown.
  void _planeTree(
    Canvas canvas,
    _Slice p,
    double x,
    double base,
    double h, {
    required bool detailed,
  }) {
    final seed = (p.at * 7).round() + (x * 13).round();
    h *= 1.25;
    final lean = (scenery.random(seed, 220) - 0.5) * h * 0.22;
    Offset at(double dx, double dy) => Offset(_x(p, x + dx), _y(p, base + dy));
    final m = _focal / p.z;
    if (detailed) {
      final w = h * 0.03;
      final trunk = [
        at(-w * 1.5, -0.5),
        at(-w - lean * 0.35, h * 0.3),
        at(lean - w * 0.7, h * 0.62),
        at(lean + w * 0.7, h * 0.62),
        at(w - lean * 0.35, h * 0.3),
        at(w * 1.5, -0.5),
      ];
      _path
        ..reset()
        ..addPolygon(trunk, true);
      canvas.drawPath(_path, _paint..color = _fog(_look.leafTrunk, p.s));
      _ink(canvas, trunk, p.s, seed);
      _path.reset();
      for (final (dx, dy) in const [(-0.3, 0.1), (0.4, 0.2), (-0.1, 0.33)]) {
        _path.addOval(
          Rect.fromCenter(
            center: at(dx * w - lean * dy, h * dy),
            width: w * 0.9 * m,
            height: h * 0.035 * m,
          ),
        );
      }
      canvas.drawPath(_path, _paint..color = _fog(_look.trunk, p.s));
    }
    Rect blob(double dx, double dy, double rx, double ry) => Rect.fromCenter(
      center: at(lean + dx * h, dy * h),
      width: 2 * rx * h * m,
      height: 2 * ry * h * m,
    );
    double some(int k) => 0.03 * (scenery.random(seed + k, 221) - 0.5);
    _blobs(
      canvas,
      [
        blob(-0.14 + some(0), 0.66, 0.13, 0.10),
        blob(0.13 + some(1), 0.64, 0.14, 0.11),
        blob(-0.08 + some(2), 0.80, 0.14, 0.12),
        blob(0.09 + some(3), 0.82, 0.13, 0.12),
        blob(some(4), 0.92, 0.10, 0.08),
      ],
      _look.leaves.$1,
      p.s,
    );
    if (!detailed) return;
    _path
      ..reset()
      ..addOval(blob(0.14 + some(1), 0.61, 0.11, 0.07))
      ..addOval(blob(0.11 + some(3), 0.78, 0.09, 0.07))
      ..addOval(blob(-0.12 + some(0), 0.62, 0.08, 0.05));
    canvas.drawPath(_path, _paint..color = _fog(_look.leaves.$2, p.s));
  }

  /// A narrow tree like a feather, bent by the wind.
  void _poplar(
    Canvas canvas,
    _Slice p,
    double x,
    double base,
    double h, {
    required bool detailed,
  }) {
    final seed = (p.at * 7).round() + (x * 13).round();
    h *= 1.35;
    final w = h * 0.1, lean = (scenery.random(seed, 220) - 0.35) * h * 0.16;
    Offset at(double dx, double dy) => Offset(_x(p, x + dx), _y(p, base + dy));
    void side(double k, {required bool up}) {
      final low = at(k * w * 1.35, h * 0.3);
      final high = at(lean * 0.4 + k * w * 0.9, h * 0.75);
      final end = up ? at(lean, h) : at(0, h * 0.07);
      up
          ? _path.cubicTo(low.dx, low.dy, high.dx, high.dy, end.dx, end.dy)
          : _path.cubicTo(high.dx, high.dy, low.dx, low.dy, end.dx, end.dy);
    }

    if (detailed) {
      _box(
        canvas,
        p,
        x,
        h * 0.012,
        base - 0.5,
        base + h * 0.12,
        _fog(_look.trunk, p.s),
      );
    }
    final foot = at(0, h * 0.07), top = at(lean, h);
    _path
      ..reset()
      ..moveTo(foot.dx, foot.dy);
    side(-1, up: true);
    side(1, up: false);
    canvas.drawPath(
      _path,
      _paint..color = _fog(detailed ? _look.conifer.$1 : _look.coniferFar, p.s),
    );
    if (p.s > _inkView) return;
    canvas.drawPath(
      _path,
      _stroke
        ..color = _inkColor(p.s)
        ..strokeWidth = _inkWidth(p.s),
    );
    if (!detailed) return;
    _path
      ..reset()
      ..moveTo(top.dx, top.dy);
    side(1, up: false);
    side(0.15, up: true);
    canvas.drawPath(_path, _paint..color = _fog(_look.conifer.$2, p.s));
    // A few strokes for the branches.
    for (var k = 0; k < 4; k++) {
      final y = 0.24 + k * 0.15;
      _ink(
        canvas,
        [
          at(lean * y * 0.4 - w * 0.55, h * y),
          at(lean * y * 0.4 - w * 0.15, h * (y + 0.1)),
        ],
        p.s,
        seed + 20 + k,
        close: false,
        width: 0.6,
      );
    }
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
        final star = Offset(x, _horizon - size.height * (0.06 + 0.75 * up));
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
      _horizon - size.height * 0.27,
    );
    final r = size.height * 0.045;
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
    final aim =
        slices[RouteScenePainter._sliceAt(slices, slices.first.at + 14)];
    final center = Offset(_x(aim, 0), _y(aim, 0) + size.height * 0.06);
    final radius = size.height * 0.42;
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
