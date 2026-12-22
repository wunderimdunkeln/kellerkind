/// What puts the drawn (Belleville) theme into the France of the 1960s:
/// parked cars, lamps, road signs, aerials and painted advertisements.
part of 'route_scene.dart';

/// A car seen from the side, from its tail to its nose, in metres. The shapes
/// are typical of the time, not true to a model.
class _CarShape {
  const _CarShape(
    this.length,
    this.width,
    this.outline,
    this.glass, {
    required this.rearWindow,
    required this.windscreen,
    this.ribbed = false,
  });

  final double length, width;

  /// Tail, roof and nose as distance from the tail and height.
  final List<(double, double)> outline;

  /// The side windows.
  final List<List<(double, double)>> glass;

  /// The pieces of [outline] that are glass, by their first point.
  final int rearWindow, windscreen;
  final bool ribbed;
}

extension _SceneSixties on RouteScenePainter {
  static const _cars = [
    // Small, with a round back and a canvas roof.
    _CarShape(
      3.8,
      1.48,
      [
        (0, 0.42),
        (0.05, 0.85),
        (0.3, 1.22),
        (0.8, 1.52),
        (1.6, 1.6),
        (2.15, 1.5),
        (2.5, 1.05),
        (3.1, 0.98),
        (3.6, 0.78),
        (3.8, 0.42),
      ],
      [
        [(0.55, 1.05), (0.85, 1.4), (1.4, 1.46), (1.4, 1.05)],
        [(1.5, 1.05), (1.5, 1.46), (2.05, 1.4), (2.3, 1.05)],
      ],
      rearWindow: 2,
      windscreen: 5,
    ),
    // Long, low and pointed.
    _CarShape(
      4.8,
      1.75,
      [
        (0, 0.4),
        (0.05, 0.72),
        (0.7, 0.95),
        (1.35, 1.38),
        (2.2, 1.47),
        (2.7, 1.38),
        (3.25, 0.98),
        (4.2, 0.82),
        (4.7, 0.6),
        (4.8, 0.38),
      ],
      [
        [(1.1, 0.98), (1.5, 1.32), (1.95, 1.37), (1.95, 0.98)],
        [(2.05, 0.98), (2.05, 1.38), (2.6, 1.32), (3.0, 0.98)],
      ],
      rearWindow: 2,
      windscreen: 5,
    ),
    // A plain estate car.
    _CarShape(
      3.65,
      1.5,
      [
        (0, 0.42),
        (0.03, 0.95),
        (0.3, 1.48),
        (1.2, 1.55),
        (2.1, 1.5),
        (2.55, 1.0),
        (3.4, 0.92),
        (3.6, 0.75),
        (3.65, 0.42),
      ],
      [
        [(0.35, 1.0), (0.5, 1.38), (0.95, 1.4), (0.95, 1.0)],
        [(1.05, 1.0), (1.05, 1.41), (1.55, 1.41), (1.55, 1.0)],
        [(1.65, 1.0), (1.65, 1.41), (2.05, 1.38), (2.35, 1.0)],
      ],
      rearWindow: 1,
      windscreen: 4,
    ),
    // A delivery van of ribbed sheet metal.
    _CarShape(
      4.3,
      1.9,
      [
        (0, 0.3),
        (0, 1.25),
        (0.05, 2.0),
        (0.25, 2.25),
        (3.0, 2.25),
        (3.25, 2.05),
        (3.55, 1.35),
        (4.15, 1.15),
        (4.3, 0.35),
      ],
      [
        [(2.45, 1.3), (2.45, 1.95), (3.1, 1.95), (3.35, 1.3)],
      ],
      rearWindow: 1,
      windscreen: 5,
      ribbed: true,
    ),
  ];
  static const _paints = [
    Color(0xFF8FA3A0),
    Color(0xFFE3D3A6),
    Color(0xFF6E8C7A),
    Color(0xFF7F2F2A),
    Color(0xFF4F6C80),
    Color(0xFFB9A98A),
    Color(0xFF3A3A38),
  ];
  static const _lampYellow = Color(0xFFF5CF55);
  static const _adverts = [
    ('APERITIF', 'ROUGE', Color(0xFF2F4F78), Color(0xFFEBCB6A)),
    ('SAVON', 'BLANC', Color(0xFF4F8C8A), Color(0xFFF0E4C2)),
    ('CHICOREE', 'DU NORD', Color(0xFFD0A23C), Color(0xFF7E2F28)),
    ('CHOCOLAT', 'FIN', Color(0xFF9A3B2C), Color(0xFFF0E4C2)),
  ];

  /// The road at [at], no matter which slice it is in.
  _Slice _roadAt(List<_Slice> slices, double at) {
    final a = at.clamp(slices.first.at, slices.last.at);
    final i = RouteScenePainter._sliceAt(slices, a);
    return _between(slices[i], slices[i + 1], a);
  }

  // ---- Along the road ----

  /// Cars, lamps and signs by the slice they are painted with. Houses are
  /// painted as a whole at their near end, so what stands in front of one has
  /// to follow it.
  Map<int, List<void Function(Canvas)>> _streetBySlice(
    List<_Slice> slices,
    Map<int, List<Object>> objects,
  ) {
    final start = slices.first.at;
    final houses = [
      for (final list in objects.values)
        for (final o in list)
          if (o is SceneBuilding && o.data.lateral.abs() < 40) o,
    ];
    final items = <(double, int, void Function(Canvas))>[];
    void add(double at, int side, void Function(Canvas) paint) =>
        items.add((at, side, paint));

    // Cars beside the rider still show their front half.
    const every = 6.5;
    for (var n = ((start - 5) / every).ceil(); n * every < start + 220; n++) {
      final at = n * every;
      for (final side in const [-1, 1]) {
        if (scenery.random(n, 400 + side) > 0.3 || !_inTown(at, side)) continue;
        add(at, side, (canvas) {
          _paintCar(canvas, slices, at, side, n * 2 + (side < 0 ? 0 : 1));
        });
      }
    }
    const lamps = 32.0, signs = 170.0;
    for (var n = ((start + 5) / lamps).ceil(); n * lamps < start + 330; n++) {
      // The telegraph poles stand on the left.
      if (!_inTown(n * lamps, 1)) continue;
      add(n * lamps, 1, (canvas) => _paintLantern(canvas, slices, n * lamps));
    }
    for (var n = ((start + 4) / signs).ceil(); n * signs < start + 240; n++) {
      if (scenery.random(n, 420) > 0.5 || _inTown(n * signs, 1)) continue;
      add(n * signs, 1, (canvas) => _paintWarning(canvas, slices, n * signs));
    }

    items.sort((a, b) => b.$1.compareTo(a.$1));
    final out = <int, List<void Function(Canvas)>>{};
    for (final (at, side, paint) in items) {
      var first = at;
      for (final h in houses) {
        if (h.data.lateral * side > 0 &&
            h.from < first &&
            2 * h.data.at - h.from > at) {
          first = h.from;
        }
      }
      final slice = first <= start
          ? 0
          : RouteScenePainter._sliceAt(slices, first);
      (out[slice] ??= []).add(paint);
    }
    return out;
  }

  /// Whether people live right beside the road.
  bool _inTown(double at, int side) {
    if (at < 0 || at > _route.lengthM) return false;
    final section = scenery.sectionAt(at);
    if (section == null) {
      return scenery.inventedLandAt(at, side) == InventedLand.village;
    }
    return !scenery.overWater(section, at) &&
        scenery.landAt(section, at, side, 0) == Land.settlement;
  }

  /// A car parked at [at], with the traffic: on the left it looks at the
  /// rider.
  void _paintCar(
    Canvas canvas,
    List<_Slice> slices,
    double at,
    int side,
    int seed,
  ) {
    final r = scenery.random(seed, 410);
    final car =
        _cars[r < 0.4
            ? 0
            : r < 0.62
            ? 1
            : r < 0.86
            ? 2
            : 3];
    final paint = _paints[(scenery.random(seed, 411) * _paints.length).floor()];
    final s = math.max(0.0, at - slices.first.at);
    final alpha = _SceneHouses._fade(s, 170, 220);
    final inner = side * (RouteScenePainter._roadHalf + 0.45);
    final outer = inner + side * car.width;
    // Projecting is the expensive part, so the road is asked only once for
    // each distance.
    final roads = <double, _Slice>{};
    Offset on(double x, double height, double across) {
      final along = side > 0 ? x : car.length - x;
      final p = roads[along] ??= _roadAt(slices, at + along);
      return Offset(_x(p, across), _y(p, height));
    }

    void fill(List<Offset> corners, Color color) {
      _path
        ..reset()
        ..addPolygon(corners, true);
      canvas.drawPath(
        _path,
        _paint..color = _fog(color, s).withValues(alpha: alpha),
      );
    }

    // Shadow on the ground.
    _path
      ..reset()
      ..addPolygon([
        on(-0.1, 0, inner - side * 0.15),
        on(car.length + 0.1, 0, inner - side * 0.15),
        on(car.length + 0.1, 0, outer),
        on(-0.1, 0, outer),
      ], true);
    canvas.drawPath(
      _path,
      _paint..color = _look.ink!.withValues(alpha: 0.35 * alpha),
    );

    // Across the car, from its far end to the near one.
    final outline = car.outline;
    final dark = Color.lerp(paint, _look.ink, 0.28)!;
    final light = Color.lerp(paint, _SceneHouses._cream, 0.25)!;
    final last = outline.length - 2;
    for (var k = 0; k <= last; k++) {
      final i = side > 0 ? last - k : k;
      final (x0, h0) = outline[i];
      final (x1, h1) = outline[i + 1];
      final corners = [
        on(x0, h0, inner),
        on(x1, h1, inner),
        on(x1, h1, outer),
        on(x0, h0, outer),
      ];
      final steep = (h1 - h0).abs() > (x1 - x0).abs();
      fill(corners, steep ? paint : light);
      if (i == car.rearWindow || i == car.windscreen) {
        final middle =
            corners.reduce((a, b) => a + b) / corners.length.toDouble();
        fill([
          for (final c in corners) Offset.lerp(middle, c, 0.8)!,
        ], _look.window);
      }
      if (s < 120) _ink(canvas, corners, s, seed + i, width: 0.4);
    }
    // The end that looks at the rider: bumper, plate and lamps.
    final front = side < 0;
    final end = front ? car.length : 0.0;
    final m = _focal / _roadAt(slices, at).z;
    if (at > slices.first.at) {
      double across(double share) => inner + side * car.width * share;
      fill([
        on(end, 0.3, inner),
        on(end, 0.3, outer),
        on(end, 0.43, outer),
        on(end, 0.43, inner),
      ], const Color(0xFFBFC2B4));
      // French plates were black.
      fill([
        on(end, 0.45, across(0.36)),
        on(end, 0.45, across(0.64)),
        on(end, 0.57, across(0.64)),
        on(end, 0.57, across(0.36)),
      ], _SceneHouses._iron);
      final nose = outline[front ? outline.length - 3 : 1];
      for (final share in const [0.14, 0.86]) {
        final lamp = on(nose.$1, front ? nose.$2 - 0.12 : 0.62, across(share));
        final size = (front ? 0.13 : 0.07) * m;
        if (size < 0.6) continue;
        canvas.drawCircle(
          lamp,
          size,
          _paint
            ..color = _fog(
              front ? _lampYellow : _look.postMark,
              s,
            ).withValues(alpha: alpha),
        );
        if (s < 90) {
          canvas.drawCircle(lamp, size, _pen(s, 0.5));
        }
      }
    }
    // The body covers the upper part of the wheels.
    const wheel = 0.31;
    for (final x in [car.length * 0.19, car.length * 0.81]) {
      List<Offset> ring(double r) => [
        for (var k = 0; k < 12; k++)
          on(
            x + r * math.cos(k * math.pi / 6),
            wheel + r * math.sin(k * math.pi / 6),
            inner - side * 0.02,
          ),
      ];
      fill(ring(wheel), _SceneHouses._iron);
      if (s < 120) fill(ring(wheel * 0.5), _SceneHouses._cream);
    }
    // The side towards the road.
    final flank = [for (final (x, h) in outline) on(x, h, inner)];
    fill(flank, dark);
    if (s < 160) {
      for (final pane in car.glass) {
        fill([for (final (x, h) in pane) on(x, h, inner)], _look.window);
      }
    }
    if (car.ribbed && s < 60) {
      final ribs = Path();
      for (var h = 0.55; h < 1.25; h += 0.14) {
        ribs.addPolygon([on(0.1, h, inner), on(3.4, h, inner)], false);
      }
      canvas.drawPath(ribs, _pen(s, 0.3));
    } else if (s < 60) {
      final doors = Path();
      final joint = (car.glass.last.first.$1 + car.glass[0].last.$1) / 2;
      doors
        ..addPolygon([on(joint, 0.4, inner), on(joint, 1.0, inner)], false)
        ..addPolygon([
          on(0.2, 0.72, inner),
          on(car.length - 0.5, 0.72, inner),
        ], false);
      canvas.drawPath(doors, _pen(s, 0.4));
    }
    _ink(canvas, flank, s, seed + 20, width: 0.7);
  }

  Paint _pen(double s, double width) => _SceneStyles._stroke
    ..color = _inkColor(s)
    ..strokeWidth = _inkWidth(s) * width;

  /// A street lamp with a bent arm.
  void _paintLantern(Canvas canvas, List<_Slice> slices, double at) {
    const height = 6.2;
    final p = _roadAt(slices, at);
    const x = RouteScenePainter._roadHalf + 2.3;
    Offset on(double dx, double h) => Offset(_x(p, x + dx), _y(p, h));
    final m = _focal / p.z;
    final arm = Path()
      ..moveTo(on(0, 0).dx, on(0, 0).dy)
      ..lineTo(on(0, height - 0.9).dx, on(0, height - 0.9).dy)
      ..quadraticBezierTo(
        on(0, height).dx,
        on(0, height).dy,
        on(-1.3, height).dx,
        on(-1.3, height).dy,
      );
    canvas.drawPath(
      arm,
      _SceneStyles._stroke
        ..color = _fog(const Color(0xFF55685F), p.s)
        ..strokeWidth = math.max(_unit, 0.12 * m),
    );
    _path
      ..reset()
      ..addPolygon([
        on(-1.1, height + 0.12),
        on(-1.9, height + 0.04),
        on(-1.8, height - 0.2),
        on(-1.2, height - 0.2),
      ], true);
    canvas.drawPath(_path, _paint..color = _fog(_SceneHouses._cream, p.s));
    if (p.s < 120) canvas.drawPath(_path, _pen(p.s, 0.5));
  }

  /// A yellow warning triangle with a red rim.
  void _paintWarning(Canvas canvas, List<_Slice> slices, double at) {
    final p = _roadAt(slices, at);
    const x = RouteScenePainter._roadHalf + 1.5;
    Offset on(double dx, double h) => Offset(_x(p, x + dx), _y(p, h));
    // Red and white rings around the post.
    for (var k = 0; k < 6; k++) {
      _box(
        canvas,
        p,
        x,
        0.05,
        k * 0.3,
        (k + 1) * 0.3,
        _fog(k.isEven ? _SceneHouses._cream : _look.postMark, p.s),
      );
    }
    for (final (half, color) in [
      (0.52, _look.postMark),
      (0.34, const Color(0xFFEDC951)),
    ]) {
      const middle = 2.08;
      final corners = [
        on(-half, middle - half * 0.58),
        on(half, middle - half * 0.58),
        on(0, middle + half * 1.15),
      ];
      _path
        ..reset()
        ..addPolygon(corners, true);
      canvas.drawPath(_path, _paint..color = _fog(color, p.s));
      _ink(canvas, corners, p.s, at.round(), width: 0.6);
    }
    // An exclamation mark, or bumps in the road.
    final sign = Path()
      ..addPolygon([on(0, 2.02), on(0, 2.26)], false)
      ..addPolygon([on(0, 1.92), on(0, 1.94)], false);
    if (p.s < 90) canvas.drawPath(sign, _pen(p.s, 1.2));
  }

  // ---- On the houses ----

  /// A television aerial at [foot], drawn in metres of [m] pixels.
  void _paintAerial(Canvas canvas, Offset foot, double m, _House h) {
    final alpha = _SceneHouses._fade(h.s, 90, 160);
    if (alpha == 0) return;
    final tilt = (h.look * 41 % 1 - 0.5) * 0.4;
    Offset on(double x, double y) =>
        foot + Offset((x + tilt * y) * m, -y * m + x * 0.25 * m);
    final path = Path()
      ..addPolygon([on(0, -0.3), on(0, 2.5)], false)
      ..addPolygon([on(-0.8, 2.3), on(0.8, 2.3)], false);
    for (var k = 0; k < 5; k++) {
      final x = -0.7 + k * 0.35, half = 0.42 - k * 0.05;
      path.addPolygon([on(x, 2.3 - half), on(x, 2.3 + half)], false);
    }
    _outline(canvas, path, h, alpha, 0.45);
  }

  /// A faded advertisement painted on a blank wall.
  void _paintAdvert(Canvas canvas, _Wall wall, _House h, double top) {
    final alpha = _SceneHouses._fade(h.s, 110, 190);
    if (alpha == 0) return;
    final (name, below, ground, letters) =
        _adverts[(h.look * 37 % 1 * _adverts.length).floor()];
    final a = wall.length * 0.1, b = wall.length * 0.9;
    final low = top * 0.4, high = top * 0.94;
    if (a < wall.from || b > wall.to) return;
    final board = Path();
    wall.add(board, a, b, low, high);
    _draw(canvas, board, ground, h, alpha * 0.78);
    _outline(canvas, board, h, alpha * 0.5, 0.4);
    if (h.s > 130) return;
    final wide = (b - a) * 0.86, middle = (a + b) / 2;
    final tall = high - low;
    for (final (text, y, size) in [
      (name, low + tall * 0.5, tall * 0.3),
      (below, low + tall * 0.14, tall * 0.2),
    ]) {
      final step = math.min(wide / text.length, size * 1.1);
      final path = Path();
      _addText(
        path,
        text,
        (x, up) =>
            wall.on(middle + (x - text.length / 2) * step, y + up * size),
      );
      canvas.drawPath(
        path,
        _SceneStyles._stroke
          ..color = _fog(letters, h.s).withValues(alpha: alpha * 0.85)
          ..strokeWidth =
              (wall.on(middle, y) - wall.on(middle, y + size * 0.17)).distance,
      );
    }
    // Where the paint has come off.
    final gone = Path();
    for (var k = 0; k < 7; k++) {
      final x = a + (b - a - 0.5) * scenery.random(h.seed + k, 430);
      final y = low + (tall - 0.3) * scenery.random(h.seed + k, 431);
      final size = 0.15 + 0.35 * scenery.random(h.seed + k, 432);
      gone.addPolygon([
        wall.on(x, y),
        wall.on(x + size, y + size * 0.2),
        wall.on(x + size * 0.8, y + size * 0.7),
        wall.on(x + size * 0.1, y + size * 0.5),
      ], true);
    }
    _draw(canvas, gone, _SceneHouses._stone.$1, h, alpha * 0.8);
  }

  /// Letters one unit apart and one unit high, placed by [on].
  void _addText(
    Path path,
    String text,
    Offset Function(double x, double up) on,
  ) {
    for (var i = 0; i < text.length; i++) {
      for (final line
          in _SceneStyles._letters[text[i]] ??
              const <List<(double, double)>>[]) {
        path.addPolygon([
          for (final (x, up) in line) on(i + 0.15 + x * 0.7, up),
        ], false);
      }
    }
  }

  /// The red lozenge of a tobacconist's, sticking out above the shop.
  void _paintCarotte(Canvas canvas, _House h, int i, double along, double y) {
    final alpha = _SceneHouses._fade(h.s, 100, 170);
    final wall = alpha == 0 ? null : _wall(h, i, y, y + 1.5, 0.9);
    if (wall == null || along < wall.from || along > wall.to) return;
    // It hangs across the pavement, so the rider sees its broad side.
    final foot = wall.on(along, y), top = wall.on(along, y + 1.5);
    final half = Offset((foot - top).distance * 0.2, 0);
    final middle = (foot + top) / 2;
    final path = Path()
      ..addPolygon([foot, middle + half, top, middle - half], true);
    _draw(canvas, path, const Color(0xFFC23A25), h, alpha);
    _outline(canvas, path, h, alpha, 0.6);
  }

  /// Soot of coal stoves and traffic below the ledges of a city house.
  void _paintSoot(
    Canvas canvas,
    _Wall wall,
    _House h,
    int storeys,
    double shop,
    double storey,
  ) {
    final alpha = _SceneHouses._fade(h.s, 110, 200);
    if (alpha == 0) return;
    final soot = Path();
    for (var f = 1; f < storeys; f++) {
      final y = shop + f * storey;
      const parts = 14;
      final span = wall.to - wall.from;
      soot.addPolygon([
        wall.on(wall.from, y),
        wall.on(wall.to, y),
        for (var k = parts; k >= 0; k--)
          wall.on(
            wall.from + span * k / parts,
            y - 0.15 - 0.85 * scenery.random(h.seed + f * 17 + k, 440),
          ),
      ], true);
    }
    canvas.drawPath(
      soot,
      _paint..color = _look.ink!.withValues(alpha: 0.13 * alpha),
    );
  }
}
