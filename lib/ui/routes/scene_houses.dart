/// Houses of the drawn (Belleville) theme: a French village, and Paris in
/// large cities.
part of 'route_scene.dart';

/// A box to put a house on: its long side runs along [u], its width along
/// [v], both as metres along the route and beside it.
class _Plot {
  _Plot(List<(double, double)> corners, this.ground, this.low)
    : _corner = corners[0],
      length = _distance(corners[0], corners[3]),
      width = _distance(corners[0], corners[1]) {
    u = _direction(corners[0], corners[3], length);
    v = _direction(corners[0], corners[1], width);
  }

  /// Height of the ground in the middle and of the lowest corner.
  final double ground, low;
  final double length, width;
  final (double, double) _corner;
  late final (double, double) u, v;

  (double, double) at(double alongU, double alongV) => (
    _corner.$1 + u.$1 * alongU + v.$1 * alongV,
    _corner.$2 + u.$2 * alongU + v.$2 * alongV,
  );

  static double _distance((double, double) a, (double, double) b) =>
      math.sqrt(math.pow(b.$1 - a.$1, 2) + math.pow(b.$2 - a.$2, 2));

  static (double, double) _direction(
    (double, double) a,
    (double, double) b,
    double length,
  ) => ((b.$1 - a.$1) / length, (b.$2 - a.$2) / length);
}

/// An upright face in the picture. Points on it are given in metres along it
/// and above the ground, and get closer together with the distance.
class _Wall {
  const _Wall(
    this.length,
    this.from,
    this.to,
    this.nearZ,
    this.farZ,
    this.corners,
    this.bottom,
    this.top,
  );

  final double length;

  /// The part in front of the eyes; walls beside the rider are cut off.
  final double from, to;
  final double nearZ, farZ;

  /// Bottom at [from] and [to], top at [to] and [from].
  final List<Offset> corners;
  final double bottom, top;

  Offset on(double along, double height) {
    final t = ((along - from) / (to - from)).clamp(0.0, 1.0);
    final f = t * farZ / (nearZ + (farZ - nearZ) * t);
    final h = (height - bottom) / (top - bottom);
    return Offset.lerp(
      Offset.lerp(corners[0], corners[1], f),
      Offset.lerp(corners[3], corners[2], f),
      h,
    )!;
  }

  /// Seen so much from the side that details would be thinner than a pixel.
  bool get narrow => (corners[0].dx - corners[1].dx).abs() < length * 0.7;

  void add(Path path, double a, double b, double low, double high) {
    if (b <= from || a >= to) return;
    path.addPolygon([on(a, low), on(b, low), on(b, high), on(a, high)], true);
  }
}

extension _SceneHouses on RouteScenePainter {
  static const _shutters = [
    Color(0xFF5C6B52),
    Color(0xFF6E4A30),
    Color(0xFF587570),
    Color(0xFF7D3E28),
    Color(0xFF8A7446),
  ];
  static const _stone = (Color(0xFFD2AA68), Color(0xFF7A5A36));
  static const _brick = Color(0xFF9C4C2B);

  /// Sunlit and in the shade. Cities are of one colour, like in the film.
  static const _cityWalls = [
    (Color(0xFFE0AC5E), Color(0xFF80562F)),
    (Color(0xFFD99A4E), Color(0xFF774A29)),
    (Color(0xFFCF8644), Color(0xFF6D4025)),
    (Color(0xFFDCB676), Color(0xFF836440)),
    (Color(0xFFB96A3A), Color(0xFF5F3622)),
  ];
  static const _shops = [
    Color(0xFF5B3522),
    Color(0xFF3F4A38),
    Color(0xFF6E2C20),
    Color(0xFF3B4F4C),
    Color(0xFF7A5327),
  ];
  static const _awnings = [
    Color(0xFFA9472B),
    Color(0xFFC58B35),
    Color(0xFF5E6B4A),
  ];
  static const _cream = Color(0xFFF0E4C2);
  static const _iron = Color(0xFF2B2A26);
  static const _signs = [
    'CAFE',
    'TABAC',
    'BAR',
    'EPICERIE',
    'CREMERIE',
    'RADIO',
    'COIFFEUR',
    'CINEMA',
    'VINS',
    'PAIN',
  ];

  /// Details appear little by little: nothing at [far], all of it at [near].
  static double _fade(double s, double near, double far) =>
      ((far - s) / (far - near)).clamp(0.0, 1.0);

  void _drawnBuilding(Canvas canvas, SceneBuilding b, List<_Slice> slices) {
    final d = b.data;
    final heights = [for (final c in b.corners) scenery.groundAt(c.$1, c.$2)];
    // Houses in the back rows are far away too, even right beside the rider.
    final ahead = math.max(0.0, b.from - slices.first.at);
    final beside = b.corners.map((c) => c.$2.abs()).reduce(math.min);
    _drawnHouse(
      canvas,
      slices,
      _Plot(
        b.corners,
        heights.reduce((a, h) => a + h) / 4,
        heights.reduce(math.min) - 0.5,
      ),
      s: math.sqrt(ahead * ahead + beside * beside),
      height: d.height,
      look: b.look,
      seed: (d.at * 3).round() + (d.lateral * 17).round(),
      city: d.city,
    );
  }

  /// A house in the invented landscape, with its front at [lateral].
  void _inventedVillageHouse(
    Canvas canvas,
    _Slice p,
    double lateral,
    double ground,
    int n,
    double size,
    List<_Slice> slices,
  ) {
    final look = scenery.random(n, 80);
    final side = lateral < 0 ? -1 : 1;
    final length = 7.5 + size * 3, width = 6.5 + look * 2.5;
    // Seen along the road, the corner on the left comes first.
    final left = side < 0 ? lateral - width : lateral;
    final right = left + width, end = p.at + length;
    _drawnHouse(
      canvas,
      slices,
      _Plot(
        [(p.at, left), (p.at, right), (end, right), (end, left)],
        ground,
        ground - 1.5,
      ),
      s: p.s,
      height: 5 + size * 3,
      look: look,
      seed: n * 90,
      city: false,
    );
  }

  /// [height] is the one on the map, [look] a random number 0..1.
  void _drawnHouse(
    Canvas canvas,
    List<_Slice> slices,
    _Plot plot, {
    required double s,
    required double height,
    required double look,
    required int seed,
    required bool city,
  }) {
    // Sheds and garages look the same everywhere.
    final paris = city && plot.length * plot.width > 70;
    final middle = plot.at(plot.length / 2, plot.width / 2).$2;
    // Crooked: the houses lean away from the road.
    final lean =
        (look * 13 % 1) * (paris ? 0.045 : 0.09) * (middle < 0 ? -1 : 1);
    final house = _House(
      plot,
      slices,
      s: s,
      look: look,
      seed: seed,
      side: middle < 0 ? -1 : 1,
      lean: lean,
    );
    paris
        ? _paintCityHouse(canvas, house, height)
        : _paintVillageHouse(canvas, house, height);
  }

  // ---- Where things are in the picture ----

  (Offset, double) _project(_House h, (double, double) c, double height) {
    final at = c.$1.clamp(h.slices.first.at, h.slices.last.at);
    final i = RouteScenePainter._sliceAt(h.slices, at);
    final p = _between(h.slices[i], h.slices[i + 1], at);
    final up = h.plot.ground + height;
    return (Offset(_x(p, c.$2 + h.lean * math.max(0, height)), _y(p, up)), p.z);
  }

  /// The part of a line that lies ahead of the eyes, as shares of it.
  (double, double)? _ahead(_House h, (double, double) a, (double, double) b) {
    final start = h.slices.first.at;
    final da = a.$1 - start, db = b.$1 - start;
    if (da <= 0 && db <= 0) return null;
    if (da < 0) return (da / (da - db), 1);
    if (db < 0) return (0, da / (da - db));
    return (0, 1);
  }

  static (double, double) _mix(
    (double, double) a,
    (double, double) b,
    double t,
  ) => (a.$1 + (b.$1 - a.$1) * t, a.$2 + (b.$2 - a.$2) * t);

  /// Side [i] of the house: 0 and 2 are the narrow ones, 1 and 3 the long
  /// ones. [out] moves it away from the house. Null if it cannot be seen.
  _Wall? _wall(_House h, int i, double low, double high, [double out = 0]) {
    final l = h.plot.length, w = h.plot.width;
    final (a, b) = switch (i) {
      0 => (h.plot.at(-out, -out), h.plot.at(-out, w + out)),
      1 => (h.plot.at(-out, w + out), h.plot.at(l + out, w + out)),
      2 => (h.plot.at(l + out, w + out), h.plot.at(l + out, -out)),
      _ => (h.plot.at(l + out, -out), h.plot.at(-out, -out)),
    };
    final part = _ahead(h, a, b);
    if (part == null) return null;
    final (t0, t1) = part;
    final p = _mix(a, b, t0), q = _mix(a, b, t1);
    final (bottomP, nearZ) = _project(h, p, low);
    final (bottomQ, farZ) = _project(h, q, low);
    final corners = [
      bottomP,
      bottomQ,
      _project(h, q, high).$1,
      _project(h, p, high).$1,
    ];
    if (!_facesRider(corners)) return null;
    final length = i.isEven ? w : l;
    return _Wall(
      length,
      t0 * length,
      math.max(t1 * length, t0 * length + 0.01),
      nearZ,
      farZ,
      corners,
      low,
      high,
    );
  }

  /// Whether a face looks at the rider and is not beside the picture.
  bool _facesRider(List<Offset> corners) {
    var turning = 0.0;
    for (var i = 0, j = corners.length - 1; i < corners.length; j = i++) {
      turning += corners[j].dx * corners[i].dy - corners[i].dx * corners[j].dy;
    }
    if (turning >= 0) return false;
    final right = _centerX * 2;
    return corners.any((c) => c.dx > 0) && corners.any((c) => c.dx < right);
  }

  /// A sloping face between two level lines; null if it cannot be seen.
  List<Offset>? _slope(
    _House h,
    ((double, double), (double, double)) lower,
    double low,
    ((double, double), (double, double)) upper,
    double high,
  ) {
    final a = _ahead(h, lower.$1, lower.$2), b = _ahead(h, upper.$1, upper.$2);
    if (a == null || b == null) return null;
    final corners = [
      _project(h, _mix(lower.$1, lower.$2, a.$1), low).$1,
      _project(h, _mix(lower.$1, lower.$2, a.$2), low).$1,
      _project(h, _mix(upper.$1, upper.$2, b.$2), high).$1,
      _project(h, _mix(upper.$1, upper.$2, b.$1), high).$1,
    ];
    return _facesRider(corners) ? corners : null;
  }

  void _fill(
    Canvas canvas,
    List<Offset> corners,
    Color color,
    _House h, {
    double ink = 1,
  }) {
    _path
      ..reset()
      ..addPolygon(corners, true);
    canvas.drawPath(_path, _paint..color = _fog(color, h.s));
    if (ink > 0) _ink(canvas, corners, h.s, h.seed, width: ink);
  }

  void _draw(Canvas canvas, Path path, Color color, _House h, double alpha) {
    if (alpha <= 0) return;
    canvas.drawPath(
      path,
      _paint..color = _fog(color, h.s).withValues(alpha: alpha),
    );
  }

  void _outline(
    Canvas canvas,
    Path path,
    _House h,
    double alpha,
    double width,
  ) {
    if (alpha <= 0) return;
    canvas.drawPath(
      path,
      _SceneStyles._stroke
        ..color = _inkColor(h.s).withValues(alpha: alpha)
        ..strokeWidth = _inkWidth(h.s) * width,
    );
  }

  /// Colour of side [i] in the low sun, which always stands in the same
  /// direction: one side of a street glows, the other lies in the shade.
  Color _shade(_House h, (Color, Color) wall, int i) {
    final (along, across) = h.outward(i);
    final heading = scenery.headingAt(math.max(0, h.plot.at(0, 0).$1));
    final light = math.cos(heading + math.atan2(across, along) - 2.2);
    return Color.lerp(wall.$2, wall.$1, (0.52 + 0.56 * light).clamp(0.0, 1.0))!;
  }

  /// Washes of paint over a plain wall: grime from below, soot from above,
  /// blotches, and hatching where it is dark.
  void _paintWash(Canvas canvas, _Wall wall, _House h, int i) {
    final alpha = _fade(h.s, 160, 260);
    if (alpha == 0 || wall.narrow) return;
    final [a, b, c, d] = wall.corners;
    final ink = _look.ink!;
    final outline = Path()..addPolygon(wall.corners, true);
    canvas.drawPath(
      outline,
      Paint()
        ..shader = ui.Gradient.linear(
          (c + d) / 2,
          (a + b) / 2,
          [
            ink.withValues(alpha: 0.24 * alpha),
            ink.withValues(alpha: 0),
            ink.withValues(alpha: 0.05 * alpha),
            ink.withValues(alpha: 0.28 * alpha),
          ],
          const [0, 0.3, 0.6, 1],
        ),
    );
    final near = _fade(h.s, 70, 120);
    if (near == 0) return;
    final seed = h.seed + i * 13;
    final dark = Path(), light = Path();
    for (var k = 0; k < 7; k++) {
      final x = wall.length * scenery.random(seed + k, 350);
      final y = wall.top * scenery.random(seed + k, 351);
      if (x < wall.from || x > wall.to) continue;
      final wide = 0.7 + 1.6 * scenery.random(seed + k, 352);
      final tall = 0.6 + 1.6 * scenery.random(seed + k, 353);
      Offset on(double dx, double dy) => wall.on(
        (x + dx).clamp(0, wall.length),
        (y + dy).clamp(wall.bottom, wall.top),
      );
      // Round blots of uneven size, bent through the middles of a polygon.
      final rim = [
        for (var q = 0; q < 8; q++)
          () {
            final r = 0.7 + 0.45 * scenery.random(seed + k * 9 + q, 354);
            final angle = q * math.pi / 4;
            return on(wide * r * math.cos(angle), tall * r * math.sin(angle));
          }(),
      ];
      final blot = k.isEven ? dark : light;
      final start = (rim.last + rim.first) / 2;
      blot.moveTo(start.dx, start.dy);
      for (var q = 0; q < 8; q++) {
        final to = (rim[q] + rim[(q + 1) % 8]) / 2;
        blot.quadraticBezierTo(rim[q].dx, rim[q].dy, to.dx, to.dy);
      }
    }
    canvas
      ..drawPath(dark, _paint..color = ink.withValues(alpha: 0.09 * near))
      ..drawPath(light, _paint..color = _cream.withValues(alpha: 0.09 * near));
    // Loose strokes of the pen below the roof and at the corners.
    final strokes = Path();
    void hatch(double x, double y, double size) {
      for (var k = 0; k < 6; k++) {
        final left = x + k * 0.17;
        if (left < wall.from || left + 0.3 > wall.to) continue;
        strokes.addPolygon([
          wall.on(left, y),
          wall.on(left + 0.3, y - size * (1 - k * 0.11)),
        ], false);
      }
    }

    for (var k = 0; k < 7; k++) {
      hatch(
        wall.length * scenery.random(seed + k, 355),
        wall.top - 0.1 - (k < 4 ? 0 : wall.top * scenery.random(seed + k, 356)),
        1.1,
      );
    }
    _outline(canvas, strokes, h, near * 0.42, 0.35);
  }

  /// Bricks where the plaster has come off.
  void _paintBricks(Canvas canvas, _Wall wall, _House h, int i) {
    final alpha = _fade(h.s, 80, 150);
    if (alpha == 0) return;
    final seed = h.seed + i * 17;
    final bare = Path(), joints = Path();
    for (var k = 0; k < 3; k++) {
      if (scenery.random(seed + k, 360) < 0.3) continue;
      final x = wall.length * scenery.random(seed + k, 361);
      final y = k == 0 ? 0.4 : wall.top * scenery.random(seed + k, 362);
      if (x - 0.6 < wall.from || x + 0.6 > wall.to) continue;
      // Rows of bricks of uneven length make a jagged edge.
      final rows = 4 + (6 * scenery.random(seed + k, 363)).floor();
      final edge = <Offset>[], back = <Offset>[];
      for (var r = 0; r <= rows; r++) {
        final swell = math.sin((r + 0.6) / (rows + 1.2) * math.pi);
        final left = x - swell * (0.4 + 0.9 * scenery.random(seed + r, 364));
        final right = x + swell * (0.4 + 0.9 * scenery.random(seed + r, 365));
        final low = (y + r * 0.2).clamp(wall.bottom, wall.top).toDouble();
        final high = (low + 0.2).clamp(wall.bottom, wall.top).toDouble();
        edge
          ..add(wall.on(left, low))
          ..add(wall.on(left, high));
        back
          ..add(wall.on(right, low))
          ..add(wall.on(right, high));
        joints.addPolygon([wall.on(left, low), wall.on(right, low)], false);
        for (var q = left + (r.isEven ? 0.2 : 0.4); q < right; q += 0.42) {
          joints.addPolygon([wall.on(q, low), wall.on(q, high)], false);
        }
      }
      bare.addPolygon([...edge, ...back.reversed], true);
    }
    _draw(canvas, bare, _brick, h, alpha * 0.8);
    _outline(canvas, joints, h, _fade(h.s, 35, 70) * 0.5, 0.3);
    _outline(canvas, bare, h, alpha * 0.6, 0.4);
  }

  /// A round-headed doorway from the ground up to [high].
  void _arch(Path path, _Wall wall, double middle, double half, double high) {
    if (middle + half <= wall.from || middle - half >= wall.to) return;
    path.addPolygon([
      wall.on(middle - half, wall.bottom),
      for (var k = 0; k <= 8; k++)
        wall.on(
          middle - half * math.cos(k * math.pi / 8),
          high - half + half * math.sin(k * math.pi / 8),
        ),
      wall.on(middle + half, wall.bottom),
    ], true);
  }

  // ---- Village ----

  /// Two or three crooked storeys of plaster or stone, a low roof of red
  /// tiles that sticks out, and shutters.
  void _paintVillageHouse(Canvas canvas, _House h, double height) {
    final plot = h.plot;
    final l = plot.length, w = plot.width;
    final storeys = l * w < 45 || height < 3.5
        ? 1
        : (height / 3).round().clamp(2, 4) + (h.look * 5 % 1 < 0.6 ? 1 : 0);
    final top = storeys * 3.0 + 0.3;
    final rise = math.min(w * 0.31, 4.6);
    final low = plot.low - plot.ground;
    final stone = h.look * 11 % 1 < 0.3;
    final wall = stone
        ? _stone
        : _look.walls[(h.look * _look.walls.length).floor() %
              _look.walls.length];
    final roof = h.look * 7 % 1 < 0.8 ? _look.tiledRoof : _look.slateRoof;
    // First of all, as walls and roof hide its foot.
    if (storeys > 1) {
      _chimney(
        canvas,
        h,
        l * 0.22,
        w / 2,
        0.45,
        0.45,
        top + rise,
        1.5,
        aerial: true,
      );
      if (l > 13) {
        _chimney(canvas, h, l * 0.8, w / 2, 0.45, 0.45, top + rise, 1.2);
      }
    }
    for (var i = 0; i < 4; i++) {
      final face = _wall(h, i, low, top);
      if (face == null) continue;
      final color = _shade(h, wall, i);
      if (i.isEven) {
        // The wall goes up to the ridge.
        Offset under(double along) => face.on(
          along,
          top + rise * (1 - (2 * along / face.length - 1).abs()),
        );
        final [a, b, ...] = face.corners;
        final middle = face.length / 2;
        _fill(
          canvas,
          [
            a,
            b,
            under(face.to),
            if (face.from < middle && face.to > middle) under(middle),
            under(face.from),
          ],
          color,
          h,
        );
      } else {
        _fill(canvas, face.corners, color, h);
      }
      _paintWash(canvas, face, h, i);
      if (!stone) _paintBricks(canvas, face, h, i);
      _paintStones(canvas, face, h, top, i, cornersOnly: !stone);
      _paintVillageFront(canvas, face, h, storeys, i, stone);
    }
    // The roof sticks out on all sides.
    const out = 0.55;
    final eaves = top - out * rise / (w / 2);
    final ridge = (plot.at(-out * 0.7, w / 2), plot.at(l + out * 0.7, w / 2));
    for (final (lower, upper, shade) in [
      (
        (plot.at(-out * 0.7, w + out), plot.at(l + out * 0.7, w + out)),
        ridge,
        roof.$1,
      ),
      (
        (plot.at(l + out * 0.7, -out), plot.at(-out * 0.7, -out)),
        (ridge.$2, ridge.$1),
        Color.lerp(roof.$1, roof.$2, 0.5)!,
      ),
    ]) {
      final face = _slope(h, lower, eaves, upper, top + rise);
      if (face == null) continue;
      _fill(canvas, face, shade, h);
      _paintTiles(canvas, face, h, l);
    }
    for (final i in const [1, 3]) {
      final edge = _wall(h, i, eaves - 0.28, eaves + 0.06, out);
      if (edge != null) _fill(canvas, edge.corners, roof.$2, h, ink: 0.7);
    }
    // The rim of the roof on the narrow sides.
    for (final (u, flip) in [(-out * 0.7, false), (l + out * 0.7, true)]) {
      final ends = [plot.at(u, -out), plot.at(u, w / 2), plot.at(u, w + out)];
      if (ends.any((c) => c.$1 <= h.slices.first.at)) continue;
      final [a, b, c] = [
        for (final (k, e) in ends.indexed)
          _project(h, e, k == 1 ? top + rise : eaves).$1,
      ];
      // Only on the side that is seen.
      if (_facesRider(flip ? [c, a, b] : [a, c, b])) {
        final thick = Offset(0, 0.26 * _focal / _project(h, ends[1], 0).$2);
        _fill(
          canvas,
          [a, b, c, c + thick, b + thick, a + thick],
          roof.$2,
          h,
          ink: 0.6,
        );
      }
    }
  }

  void _paintVillageFront(
    Canvas canvas,
    _Wall wall,
    _House h,
    int storeys,
    int i,
    bool stone,
  ) {
    final shapes = _fade(h.s, 150, 260), details = _fade(h.s, 70, 130);
    if (shapes == 0 || wall.narrow) return;
    final front = h.facesRoad(i);
    if (i == 0 && !front && storeys > 1 && h.look * 31 % 1 < 0.3) {
      _paintWear(canvas, wall, h, h.seed, details);
      return _paintAdvert(canvas, wall, h, storeys * 3.0 + 0.3);
    }
    final columns = (wall.length / 2.5).floor().clamp(1, 14);
    final every = wall.length / columns;
    final seed = h.seed + i * 50;
    final cafe = front && storeys > 1 && h.look * 17 % 1 < 0.22;
    final door = front ? (h.look * 23 % 1 * columns).floor() : -1;
    final frames = Path(), glass = Path(), shutters = Path();
    final doors = Path(), boxes = Path(), flowers = Path();
    for (var f = 0; f < storeys; f++) {
      if (f == 0 && cafe) continue;
      for (var c = 0; c < columns; c++) {
        final middle = (c + 0.5) * every;
        if (f == 0 && c == door) {
          _arch(frames, wall, middle, 0.85, 2.75);
          _arch(doors, wall, middle, 0.6, 2.5);
          continue;
        }
        final r = scenery.random(seed + f * 31 + c * 7, 310);
        // Narrow sides are often blank.
        if (r < (front ? 0.06 : 0.35)) continue;
        final low = f * 3.0 + 0.85;
        final high = low + (f == storeys - 1 && storeys > 2 ? 1.1 : 1.7);
        wall.add(frames, middle - 0.48, middle + 0.48, low - 0.12, high + 0.14);
        wall.add(glass, middle - 0.35, middle + 0.35, low, high);
        if (every > 2.2 && r < 0.62) {
          wall.add(shutters, middle - 0.88, middle - 0.42, low - 0.05, high);
          wall.add(shutters, middle + 0.42, middle + 0.88, low - 0.05, high);
        }
        if (f > 0 && r > 0.85) {
          wall.add(boxes, middle - 0.6, middle + 0.6, low - 0.3, low - 0.08);
          for (var k = 0; k < 4; k++) {
            final x = middle - 0.45 + k * 0.3;
            wall.add(flowers, x - 0.13, x + 0.13, low - 0.12, low + 0.12);
          }
        }
      }
    }
    final paint = _shutters[(h.look * 29 % 1 * _shutters.length).floor()];
    _draw(canvas, frames, _shade(h, _stone, i), h, shapes * 0.85);
    _draw(canvas, glass, _look.window, h, shapes);
    _draw(canvas, shutters, paint, h, shapes);
    _draw(canvas, doors, Color.lerp(paint, _iron, 0.45)!, h, shapes);
    _draw(canvas, boxes, _look.post, h, details);
    _draw(canvas, flowers, _look.postMark, h, details);
    frames
      ..addPath(shutters, Offset.zero)
      ..addPath(doors, Offset.zero);
    _outline(canvas, frames, h, details * 0.9, 0.45);
    // Louvres, and the bars of the windows.
    if (h.s < 45) {
      final lines = Path();
      for (var f = cafe ? 1 : 0; f < storeys; f++) {
        for (var c = 0; c < columns; c++) {
          if (f == 0 && c == door) continue;
          final r = scenery.random(seed + f * 31 + c * 7, 310);
          if (r < (front ? 0.06 : 0.35)) continue;
          final x = (c + 0.5) * every;
          if (x < wall.from || x > wall.to) continue;
          final low = f * 3.0 + 0.85;
          final high = low + (f == storeys - 1 && storeys > 2 ? 1.1 : 1.7);
          lines
            ..addPolygon([wall.on(x, low), wall.on(x, high)], false)
            ..addPolygon([
              wall.on(x - 0.35, low + 0.9),
              wall.on(x + 0.35, low + 0.9),
            ], false);
          if (every <= 2.2 || r >= 0.62) continue;
          for (var y = low + 0.2; y < high - 0.1; y += 0.24) {
            for (final a in const [-0.84, 0.46]) {
              lines.addPolygon([
                wall.on(x + a, y),
                wall.on(x + a + 0.38, y),
              ], false);
            }
          }
        }
      }
      _outline(canvas, lines, h, _fade(h.s, 25, 45) * 0.7, 0.35);
    }
    if (!stone) _paintWear(canvas, wall, h, seed, details);
    if (cafe) _paintShop(canvas, wall, h, i, 3.0, wall.length, seed);
  }

  /// Blocks of stone here and there, more at the corners.
  void _paintStones(
    Canvas canvas,
    _Wall wall,
    _House h,
    double top,
    int i, {
    required bool cornersOnly,
  }) {
    final alpha = _fade(h.s, 50, 110);
    if (alpha == 0) return;
    final stones = Path();
    final rows = (top / 0.5).floor();
    for (var r = 0; r < rows; r++) {
      final long = r.isEven ? 0.75 : 0.45;
      wall.add(stones, 0, long, r * 0.5, r * 0.5 + 0.46);
      wall.add(
        stones,
        wall.length - long,
        wall.length,
        r * 0.5,
        r * 0.5 + 0.46,
      );
    }
    final n = cornersOnly ? 0 : (wall.length * top / 3.5).round().clamp(4, 40);
    for (var k = 0; k < n; k++) {
      final x = wall.length * scenery.random(h.seed + k, 320 + i);
      final row = (rows * scenery.random(h.seed + k, 325 + i)).floor() * 0.5;
      wall.add(stones, x, x + 0.7, row, row + 0.4);
    }
    _draw(
      canvas,
      stones,
      cornersOnly ? _shade(h, _stone, i) : _stone.$2,
      h,
      alpha * (cornersOnly ? 0.75 : 0.3),
    );
    _outline(canvas, stones, h, alpha * 0.5, 0.35);
  }

  /// Dirt rising from the ground and cracks in the plaster.
  void _paintWear(Canvas canvas, _Wall wall, _House h, int seed, double alpha) {
    if (alpha == 0) return;
    final from = wall.from, span = wall.to - wall.from;
    final dirt = Path()
      ..addPolygon([
        wall.on(from, wall.bottom),
        wall.on(wall.to, wall.bottom),
        for (var k = 6; k >= 0; k--)
          wall.on(
            from + span * k / 6,
            0.5 + 0.9 * scenery.random(seed + k, 311),
          ),
      ], true);
    canvas.drawPath(
      dirt,
      _paint..color = _look.ink!.withValues(alpha: 0.13 * alpha),
    );
    final cracks = Path();
    for (var k = 0; k < 3; k++) {
      final x = wall.length * (0.08 + 0.84 * scenery.random(seed + k, 312));
      final y = wall.top * (0.3 + 0.65 * scenery.random(seed + k, 313));
      if (x < from || x > wall.to) continue;
      cracks.addPolygon([
        wall.on(x, y),
        wall.on(x + 0.2, y - 0.5),
        wall.on(x - 0.1, y - 0.9),
        wall.on(x + 0.2, y - 1.5),
      ], false);
    }
    _outline(canvas, cracks, h, alpha * 0.8, 0.45);
  }

  /// Rows of tiles on a slope of the roof.
  void _paintTiles(Canvas canvas, List<Offset> slope, _House h, double length) {
    final alpha = _fade(h.s, 60, 120);
    if (alpha == 0) return;
    final [a, b, c, d] = slope;
    final lines = Path();
    final n = (length / 0.9).round().clamp(4, 26);
    for (var k = 1; k < n; k++) {
      // Broken lines, as if only some of the tiles were drawn.
      final from = 0.7 * scenery.random(h.seed + k, 330);
      final foot = Offset.lerp(a, b, k / n)!, head = Offset.lerp(d, c, k / n)!;
      lines.addPolygon([
        Offset.lerp(foot, head, from)!,
        Offset.lerp(foot, head, math.min(1, from + 0.4))!,
      ], false);
    }
    _outline(canvas, lines, h, alpha * 0.6, 0.4);
  }

  /// A box on the roof around [u], [v]; its foot is hidden by the roof.
  void _chimney(
    Canvas canvas,
    _House h,
    double u,
    double v,
    double halfU,
    double halfV,
    double roof,
    double height, {
    int pots = 1,
    bool aerial = false,
  }) {
    final alpha = _fade(h.s, 260, 330);
    if (alpha == 0) return;
    final p = h.plot;
    if (p.at(u, v).$1 < h.slices.first.at + 3) return;
    final box = _House(
      _Plot(
        [
          p.at(u - halfU, v - halfV),
          p.at(u - halfU, v + halfV),
          p.at(u + halfU, v + halfV),
          p.at(u + halfU, v - halfV),
        ],
        p.ground,
        p.low,
      ),
      h.slices,
      s: h.s,
      look: h.look,
      seed: h.seed + 9,
      side: h.side,
      lean: h.lean,
    );
    if (aerial && h.look * 43 % 1 < 0.7) {
      final (foot, z) = _project(h, p.at(u, v - halfV * 0.5), roof + height);
      _paintAerial(canvas, foot, _focal / z, h);
    }
    for (var k = 0; k < pots; k++) {
      final (foot, z) = _project(
        h,
        p.at(u, v + halfV * (pots == 1 ? 0 : -0.8 + 1.6 * k / (pots - 1))),
        roof + height,
      );
      final m = _focal / z;
      _path
        ..reset()
        ..addRect(
          Rect.fromLTRB(
            foot.dx - 0.16 * m,
            foot.dy - 0.65 * m,
            foot.dx + 0.16 * m,
            foot.dy + 0.2 * m,
          ),
        );
      _draw(canvas, _path, _look.tiledRoof.$1, h, alpha);
      _outline(canvas, _path, h, _fade(h.s, 90, 160), 0.45);
    }
    for (var i = 0; i < 4; i++) {
      final side = _wall(box, i, roof - 1.2, roof + height);
      if (side != null) {
        _fill(canvas, side.corners, _shade(h, _stone, i), box, ink: 0.7);
      }
    }
  }

  // ---- City ----

  /// A Paris block: pale stone, tall windows, iron balconies, a steep zinc
  /// roof with dormers and shops along the pavement.
  void _paintCityHouse(Canvas canvas, _House h, double height) {
    const shop = 4.2, storey = 3.25, steep = 3.9, inset = 1.5;
    final plot = h.plot;
    final l = plot.length, w = plot.width;
    // Many heights are missing on the map, so low ones say little.
    final storeys = math.max(
      (height / 3.3).round().clamp(5, 9),
      5 + (h.look * 19 % 1 * 3).floor(),
    );
    final top = shop + (storeys - 1) * storey;
    final wall =
        _cityWalls[(h.look * _cityWalls.length).floor() % _cityWalls.length];
    final low = plot.low - plot.ground;
    // Chimneys stand in rows on the walls between the houses.
    for (final u in [0.8, l - 0.8]) {
      _chimney(
        canvas,
        h,
        u,
        w / 2,
        0.4,
        math.min(w * 0.28, 2.6),
        top + steep,
        1.7,
        pots: 4,
        aerial: u == 0.8,
      );
    }
    for (var i = 0; i < 4; i++) {
      final face = _wall(h, i, low, top);
      if (face == null) continue;
      _fill(canvas, face.corners, _shade(h, wall, i), h);
      _paintCityFront(canvas, face, h, i, storeys, shop, storey, wall);
    }
    final (light, dark) = _look.slateRoof;
    final deep = math.min(inset, w * 0.3);
    for (var i = 0; i < 4; i++) {
      final (lower, upper) = switch (i) {
        0 => (
          (plot.at(0, 0), plot.at(0, w)),
          (plot.at(deep, deep), plot.at(deep, w - deep)),
        ),
        1 => (
          (plot.at(0, w), plot.at(l, w)),
          (plot.at(deep, w - deep), plot.at(l - deep, w - deep)),
        ),
        2 => (
          (plot.at(l, w), plot.at(l, 0)),
          (plot.at(l - deep, w - deep), plot.at(l - deep, deep)),
        ),
        _ => (
          (plot.at(l, 0), plot.at(0, 0)),
          (plot.at(l - deep, deep), plot.at(deep, deep)),
        ),
      };
      final face = _slope(h, lower, top, upper, top + steep);
      if (face != null) {
        _fill(canvas, face, i.isEven ? light : Color.lerp(light, dark, .6)!, h);
        _paintTiles(canvas, face, h, l * 0.4);
        _paintDormers(canvas, h, i, top, wall);
      }
      final cornice = _wall(h, i, top - 0.35, top + 0.15, 0.45);
      if (cornice != null) {
        _fill(canvas, cornice.corners, _shade(h, wall, i), h, ink: .7);
      }
    }
  }

  /// Towers of the big city in the haze behind the houses, higher the deeper
  /// the road leads into it.
  void _paintTowers(Canvas canvas, double at, double heading) {
    var near = 0.0;
    for (final section in scenery.sectionsBetween(at - 300, at + 900)) {
      for (final b in section.data.buildings) {
        if (!b.city) continue;
        near += math.max(0, 1 - (b.at - at - 300).abs() / 600);
      }
    }
    final size = 1080 * _unit * (near / 60).clamp(0.0, 1.0);
    if (size < 1) return;
    const every = math.pi / 45;
    final light = Color.lerp(_look.horizon, const Color(0xFFD98F4C), 0.5)!;
    final dark = Color.lerp(_look.horizon, const Color(0xFF8A6A48), 0.55)!;
    for (var k = 0; k < 90; k++) {
      // They stand in groups, with gaps to the open sky.
      final group = scenery.random(k ~/ 6, 370);
      if (scenery.random(k, 371) > 0.25 + 0.6 * group) continue;
      var turn = (k * every - heading) % (2 * math.pi);
      if (turn > math.pi) turn -= 2 * math.pi;
      if (turn.abs() > 1.1) continue;
      final x = _centerX + _focal * turn;
      final height =
          size * (0.09 + 0.24 * group * (0.4 + 0.6 * scenery.random(k, 372)));
      final half = 1080 * _unit * (0.012 + 0.014 * scenery.random(k, 373));
      double y(double share) => _horizon - height * share;
      // Three steps and a spire, the right half in the shade.
      final steps = [(1.0, 0.0, 0.55), (0.68, 0.55, 0.76), (0.4, 0.76, 0.88)];
      final all = Path(), shade = Path();
      for (final (wide, low, high) in steps) {
        all.addRect(
          Rect.fromLTRB(x - half * wide, y(high), x + half * wide, y(low)),
        );
        shade.addRect(
          Rect.fromLTRB(
            x + half * wide * 0.2,
            y(high),
            x + half * wide,
            y(low),
          ),
        );
      }
      all.addPolygon([
        Offset(x - half * 0.3, y(0.88)),
        Offset(x, y(1.12)),
        Offset(x + half * 0.3, y(0.88)),
      ], true);
      canvas
        ..drawPath(all, _paint..color = light)
        ..drawPath(shade, _paint..color = dark);
      final lines = Path();
      for (final (wide, low, high) in steps) {
        lines
          ..moveTo(x - half * wide * 1.12, y(high))
          ..lineTo(x + half * wide * 1.12, y(high));
        for (final share in const [-0.55, -0.15, 0.5]) {
          lines
            ..moveTo(x + half * wide * share, y(low))
            ..lineTo(x + half * wide * share, y(high));
        }
      }
      canvas.drawPath(
        lines,
        _SceneStyles._stroke
          ..color = Color.lerp(dark, _look.ink, 0.35)!.withValues(alpha: 0.6)
          ..strokeWidth = _unit * 1.2,
      );
    }
  }

  void _paintDormers(
    Canvas canvas,
    _House h,
    int i,
    double top,
    (Color, Color) stone,
  ) {
    final alpha = _fade(h.s, 170, 260);
    final wall = alpha == 0 ? null : _wall(h, i, top, top + 3, -0.35);
    if (wall == null) return;
    final n = (wall.length / 3.6).floor().clamp(1, 12);
    final frames = Path(), glass = Path();
    for (var k = 0; k < n; k++) {
      final x = (k + 0.5) * wall.length / n;
      if (x - 0.8 < wall.from || x + 0.8 > wall.to) continue;
      frames.addPolygon([
        wall.on(x - 0.75, top + 0.3),
        wall.on(x + 0.75, top + 0.3),
        wall.on(x + 0.75, top + 2.3),
        wall.on(x, top + 3.0),
        wall.on(x - 0.75, top + 2.3),
      ], true);
      wall.add(glass, x - 0.42, x + 0.42, top + 0.55, top + 2.1);
    }
    _draw(canvas, frames, _shade(h, stone, i), h, alpha);
    _draw(canvas, glass, _look.window, h, alpha);
    _outline(canvas, frames, h, _fade(h.s, 90, 160), 0.55);
  }

  void _paintCityFront(
    Canvas canvas,
    _Wall wall,
    _House h,
    int i,
    int storeys,
    double shop,
    double storey,
    (Color, Color) stone,
  ) {
    final shapes = _fade(h.s, 170, 280), details = _fade(h.s, 80, 150);
    if (shapes == 0 || wall.narrow) return;
    final front = h.facesRoad(i);
    final columns = (wall.length / 2.3).floor().clamp(1, 28);
    final every = wall.length / columns;
    final frames = Path(), glass = Path(), rails = Path(), bars = Path();
    final seed = h.seed + i * 50;
    _paintWash(canvas, wall, h, i);
    if (!front) _paintBricks(canvas, wall, h, i);
    _paintSoot(canvas, wall, h, storeys, shop, storey);
    for (var f = 1; f < storeys; f++) {
      final low = shop + (f - 1) * storey + 0.25;
      final high = low + (f == storeys - 1 ? 2.0 : 2.4);
      // Long balconies on the second floor and below the roof.
      final balcony = f == 2 || f == storeys - 1 && storeys > 4;
      for (var c = 0; c < columns; c++) {
        // Walls towards the neighbours have few windows.
        if (!front && scenery.random(seed + f * 31 + c * 7, 310) < 0.3) {
          continue;
        }
        final x = (c + 0.5) * every;
        wall.add(frames, x - 0.58, x + 0.58, low - 0.1, high + 0.22);
        wall.add(glass, x - 0.4, x + 0.4, low, high);
        if (!balcony) wall.add(rails, x - 0.52, x + 0.52, low, low + 0.75);
        if (h.s < 60 && x > wall.from && x < wall.to) {
          bars.addPolygon([wall.on(x, low), wall.on(x, high)], false);
        }
      }
    }
    _draw(
      canvas,
      frames,
      Color.lerp(_shade(h, stone, i), _cream, 0.4)!,
      h,
      shapes * 0.8,
    );
    _draw(canvas, glass, _look.window, h, shapes * 0.9);
    _draw(canvas, rails, _iron, h, details * 0.6);
    _outline(canvas, frames, h, details * 0.8, 0.4);
    _outline(canvas, bars, h, _fade(h.s, 35, 60) * 0.7, 0.4);
    // Lines between the storeys.
    final ledges = Path();
    for (var f = 1; f < storeys; f++) {
      final y = shop + (f - 1) * storey;
      ledges.addPolygon([wall.on(wall.from, y), wall.on(wall.to, y)], false);
    }
    _outline(canvas, ledges, h, details * 0.6, 0.45);
    _paintWear(canvas, wall, h, seed, details);
    if (front) {
      _paintShop(canvas, wall, h, i, shop, 6.5, seed);
      for (final f in [2, if (storeys > 4) storeys - 1]) {
        _paintBalcony(canvas, h, i, shop + (f - 1) * storey);
      }
    } else {
      if (i == 0 && h.look * 31 % 1 < 0.25) {
        return _paintAdvert(canvas, wall, h, shop + storey * 2.6);
      }
      final arch = Path();
      _arch(arch, wall, wall.length / 2, 1, 3.2);
      _draw(canvas, arch, _look.window, h, shapes * 0.7);
    }
  }

  void _paintBalcony(Canvas canvas, _House h, int i, double y) {
    final alpha = _fade(h.s, 130, 220);
    final edge = alpha == 0 ? null : _wall(h, i, y, y + 1.05, 0.8);
    if (edge == null) return;
    final rail = Path()..addPolygon(edge.corners, true);
    _draw(canvas, rail, _iron, h, alpha * 0.32);
    final slab = Path();
    edge.add(slab, edge.from, edge.to, y - 0.12, y + 0.12);
    _draw(canvas, slab, _stone.$2, h, alpha);
    final iron = Path()
      ..addPolygon([edge.on(edge.from, y + 1), edge.on(edge.to, y + 1)], false)
      ..addPolygon([edge.on(edge.from, y), edge.on(edge.to, y)], false);
    if (h.s < 90) {
      final n = (edge.length / 0.45).round().clamp(4, 90);
      for (var k = 0; k <= n; k++) {
        final x = edge.length * k / n;
        if (x < edge.from || x > edge.to) continue;
        iron.addPolygon([edge.on(x, y), edge.on(x, y + 1)], false);
      }
    }
    _outline(canvas, iron, h, alpha, 0.5);
  }

  /// Shop windows along the ground floor, one every [every] metres, with a
  /// sign and an awning.
  void _paintShop(
    Canvas canvas,
    _Wall wall,
    _House h,
    int i,
    double height,
    double every,
    int seed,
  ) {
    final shapes = _fade(h.s, 170, 260), details = _fade(h.s, 70, 130);
    final n = (wall.length / every).round().clamp(1, 12);
    final each = wall.length / n;
    final top = height - 0.35;
    // Awnings stick out, so they need lines of their own.
    final hem = _wall(h, i, top - 1.35, top, 1.5);
    for (var k = 0; k < n; k++) {
      final a = k * each + 0.35, b = (k + 1) * each - 0.35;
      if (b <= wall.from || a >= wall.to) continue;
      final r = scenery.random(seed + k, 340);
      final color = _shops[(r * _shops.length).floor()];
      final front = Path(), glass = Path();
      wall.add(front, a, b, wall.bottom, top);
      final door = a + (b - a) * 0.4;
      wall
        ..add(glass, a + 0.25, door - 0.15, 0.7, top - 0.85)
        ..add(glass, door, door + 1, wall.bottom, top - 0.85)
        ..add(glass, door + 1.15, b - 0.25, 0.7, top - 0.85);
      _draw(canvas, front, color, h, shapes);
      // Many names are painted on a band of pale stone.
      final band = r * 71 % 1 < 0.55;
      if (band) {
        final stone = Path();
        wall.add(stone, a, b, top - 0.82, top);
        _draw(canvas, stone, _shade(h, _stone, i), h, shapes);
      }
      _draw(canvas, glass, _look.window, h, shapes * 0.75);
      front.addPath(glass, Offset.zero);
      _outline(canvas, front, h, details, 0.5);
      final text = _signs[(r * 97 % 1 * _signs.length).floor()];
      if (h.s < 90) {
        _paintSign(
          canvas,
          wall,
          h,
          text,
          (a + b) / 2,
          top - 0.68,
          band ? _look.ink! : _cream,
        );
      }
      if (text == 'TABAC') _paintCarotte(canvas, h, i, b, top + 0.1);
      if (hem == null || r * 31 % 1 < 0.4) continue;
      final cloth = _awnings[(r * 53 % 1 * _awnings.length).floor()];
      if (a < math.max(wall.from, hem.from) || b > math.min(wall.to, hem.to)) {
        continue;
      }
      const stripes = 8;
      final pale = Path(), all = Path();
      for (var q = 0; q < stripes; q++) {
        final x0 = a + (b - a) * q / stripes;
        final x1 = a + (b - a) * (q + 1) / stripes;
        (q.isEven ? all : pale).addPolygon([
          wall.on(x0, top - 0.8),
          wall.on(x1, top - 0.8),
          hem.on(x1, top - 1.35),
          hem.on(x1, top - 1.65),
          hem.on(x0, top - 1.65),
          hem.on(x0, top - 1.35),
        ], true);
      }
      _draw(canvas, all, cloth, h, shapes);
      _draw(canvas, pale, Color.lerp(_cream, cloth, 0.3)!, h, shapes);
      final edge = Path()
        ..addPolygon([
          wall.on(a, top - 0.8),
          wall.on(b, top - 0.8),
          hem.on(b, top - 1.35),
          hem.on(b, top - 1.65),
          hem.on(a, top - 1.65),
          hem.on(a, top - 1.35),
        ], true)
        ..addPolygon([hem.on(a, top - 1.35), hem.on(b, top - 1.35)], false);
      _outline(canvas, edge, h, details, 0.6);
    }
  }

  void _paintSign(
    Canvas canvas,
    _Wall wall,
    _House h,
    String text,
    double middle,
    double y,
    Color color,
  ) {
    const wide = 0.52, tall = 0.42;
    final start = middle - text.length * wide / 2;
    if (start < wall.from || start + text.length * wide > wall.to) return;
    // Not readable any more when seen from the side.
    if ((wall.on(start, y) - wall.on(middle, y)).distance <
        (wall.on(middle, y) - wall.on(middle, y + tall)).distance) {
      return;
    }
    final path = Path();
    _addText(path, text, (x, up) => wall.on(start + x * wide, y + up * tall));
    canvas.drawPath(
      path,
      _SceneStyles._stroke
        ..color = _fog(color, h.s).withValues(alpha: _fade(h.s, 50, 90))
        ..strokeWidth =
            (wall.on(middle, y) - wall.on(middle, y + 0.08)).distance,
    );
  }
}

/// A house while it is being painted.
class _House {
  _House(
    this.plot,
    this.slices, {
    required this.s,
    required this.look,
    required this.seed,
    required this.side,
    required this.lean,
  });

  final _Plot plot;
  final List<_Slice> slices;

  /// Metres from the rider.
  final double s;
  final double look;
  final int seed;

  /// Side of the road, -1 is left, and how far the walls lean per metre.
  final int side;
  final double lean;

  /// Direction side [i] looks to, along the road and across it.
  (double, double) outward(int i) => switch (i) {
    0 => (-plot.u.$1, -plot.u.$2),
    1 => plot.v,
    2 => plot.u,
    _ => (-plot.v.$1, -plot.v.$2),
  };

  /// Whether side [i] of the house looks at the road.
  bool facesRoad(int i) {
    final (_, across) = outward(i);
    return across * side < -0.7;
  }
}
