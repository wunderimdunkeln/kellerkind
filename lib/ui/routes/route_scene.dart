/// The road ahead, drawn from the route's elevation and bends.
///
/// Nothing is loaded or stored for it: hills, fields, trees and houses come
/// from a hash of the route and the position, so the same place looks the
/// same on every ride. A frame is a few hundred flat shapes, painted 30
/// times a second while the bike moves and not at all while it stands.
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../player/workout_player.dart' show PlayerState;
import '../../routes/route_player.dart';
import '../../routes/route_profile.dart';
import '../../theme/tokens.dart';

/// Shows the road at the position of [player] and moves along with it.
class RouteScene extends StatefulWidget {
  const RouteScene({super.key, required this.player});
  final RoutePlayer player;

  @override
  State<RouteScene> createState() => _RouteSceneState();
}

class _RouteSceneState extends State<RouteScene> {
  static const _frame = Duration(milliseconds: 33);

  late final RouteScenery _scenery = RouteScenery(widget.player.route);
  late final ValueNotifier<double> _shown = ValueNotifier(
    widget.player.distance,
  );
  final Stopwatch _clock = Stopwatch();
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    widget.player.addListener(_update);
    _update();
  }

  @override
  void dispose() {
    widget.player.removeListener(_update);
    _timer?.cancel();
    _shown.dispose();
    super.dispose();
  }

  /// Frames only run while there is something moving.
  void _update() {
    final p = widget.player;
    final moving = p.state == PlayerState.running && p.speedMs > 0;
    if (moving && _timer == null) {
      _clock
        ..reset()
        ..start();
      _timer = Timer.periodic(_frame, (_) => _advance());
    } else if (!moving && _timer != null) {
      _timer!.cancel();
      _timer = null;
      _shown.value = p.distance;
    }
  }

  /// The player only moves four times a second. In between the picture
  /// rolls on at the current speed and is pulled gently to the real place.
  void _advance() {
    final p = widget.player;
    final dt = _clock.elapsedMicroseconds / 1e6;
    _clock.reset();
    final next = _shown.value + p.speedMs * dt;
    final error = p.distance - next;
    _shown.value = error.abs() > 20 ? p.distance : next + error * 0.05;
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      painter: RouteScenePainter(_scenery, _shown),
      size: Size.infinite,
    ),
  );
}

enum _Land { meadow, field, forest, village, alpine }

/// Decides what stands where along a route.
class RouteScenery {
  RouteScenery(this.route)
    : _seed = stableHash(route.id),
      _heading = _headings(route);

  final RouteProfile route;
  final int _seed;

  /// Direction of the road at each point in radians, for the panorama.
  final Float32List _heading;

  /// Above this there are no fields and few trees, in metres.
  static const _treeLine = 1700.0;

  static Float32List _headings(RouteProfile r) {
    final out = Float32List(r.bends.length);
    var sum = 0.0;
    for (var i = 0; i < out.length; i++) {
      sum += r.bends[i] * math.pi / 180;
      out[i] = sum;
    }
    return out;
  }

  double headingAt(double meters) {
    final x = (meters / route.stepM).clamp(0.0, _heading.length - 1.0);
    final i = math.min(x.floor(), _heading.length - 2);
    return _heading[i] + (_heading[i + 1] - _heading[i]) * (x - i);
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

  _Land _landAt(double meters, int side) {
    if (route.elevationAt(meters) > _treeLine) return _Land.alpine;
    // Large areas of one kind, with single plots of something else.
    final area = wave(meters / 700, 10 + side);
    final plot = random(meters ~/ 120, 20 + side);
    if (area > 0.45) return _Land.forest;
    if (area < -0.55) return plot < 0.5 ? _Land.village : _Land.meadow;
    return plot < 0.35 ? _Land.field : _Land.meadow;
  }

  /// How much higher the land is [lateral] metres beside the road.
  double _rise(double meters, int side, double lateral) =>
      math.max(0, lateral - RouteScenePainter._verge) *
      0.11 *
      wave(meters / 170, 30 + side);
}

class RouteScenePainter extends CustomPainter {
  RouteScenePainter(this.scenery, this.distance) : super(repaint: distance);

  final RouteScenery scenery;

  /// Position on the route in metres; the picture follows it.
  final ValueNotifier<double> distance;

  static const _cameraHeight = 2.4;
  static const _roadHalf = 3.0;
  static const _verge = 6.0;
  static const _view = 900.0;
  static const _objectView = 330.0;
  static const _objectEvery = 11.0;
  static const _postEvery = 50.0;

  static const _sky = Color(0xFFC9DFEE);
  static const _haze = Color(0xFFEFF3F2);
  static const _ridgeFar = Color(0xFFCBD8DF);
  static const _ridgeNear = Color(0xFFB4C8C4);
  static const _road = Color(0xFF8A8F96);
  static const _roadAlt = Color(0xFF858A91);
  static const _line = Color(0xFFFFFFFF);

  final Paint _paint = Paint();
  final Path _path = Path();

  // Set per frame.
  double _focal = 0;
  double _centerX = 0;
  double _horizon = 0;

  RouteProfile get _route => scenery.route;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    final d = distance.value;
    _focal = size.height * 0.95;
    _centerX = size.width / 2;
    // The view follows the slope halfway: a climb still rises ahead and a
    // descent drops away, but the road stays in the picture.
    final ahead =
        (_route.elevationAt(d + 40) - _route.elevationAt(d)) / 40 * 0.5;
    _horizon = size.height * 0.44 + _focal * ahead;

    _paintBackground(canvas, size, d);
    final slices = _slices(d);
    // Far to near, so hills hide what lies behind them.
    for (var i = slices.length - 1; i > 0; i--) {
      _paintSlice(canvas, slices[i - 1], slices[i], d);
    }
    canvas.restore();
  }

  void _paintBackground(Canvas canvas, Size size, double d) {
    final sky = Rect.fromLTRB(0, 0, size.width, math.max(1, _horizon));
    canvas.drawRect(
      sky,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [_sky, _haze],
        ).createShader(sky),
    );
    final heading = scenery.headingAt(d);
    _ridge(canvas, size, heading, 40, 0.13, 0.9, _ridgeFar);
    _ridge(canvas, size, heading, 41, 0.065, 1.7, _ridgeNear);
    canvas.drawRect(
      Rect.fromLTRB(0, _horizon - 1, size.width, size.height),
      _paint..color = _fog(const Color(0xFFC9DBB2), _view),
    );
  }

  /// A mountain silhouette that turns with the road.
  void _ridge(
    Canvas canvas,
    Size size,
    double heading,
    int purpose,
    double height,
    double detail,
    Color color,
  ) {
    const step = 0.09; // radians between two peaks or dips
    final half = math.atan(size.width / 2 / _focal) + step * 2;
    final first = ((heading - half) / step).floor();
    final last = ((heading + half) / step).ceil();
    _path
      ..reset()
      ..moveTo(-1, _horizon + 1);
    for (var i = first; i <= last; i++) {
      final x = _centerX + _focal * (i * step - heading);
      final h = 0.55 + 0.45 * scenery.wave(i * step * detail * 4, purpose);
      final jag = 0.75 + 0.25 * scenery.random(i, purpose);
      _path.lineTo(x, _horizon - size.height * height * h * jag);
    }
    _path
      ..lineTo(size.width + 1, _horizon + 1)
      ..close();
    canvas.drawPath(_path, _paint..color = color);
  }

  /// Cross sections of the road from near to far. They sit at fixed places
  /// on the route, close together near the rider.
  List<_Slice> _slices(double d) {
    final out = <_Slice>[];
    final base = _route.elevationAt(d) + _cameraHeight;
    var s = 1.6;
    var x = 0.0, z = s, angle = 0.0;
    while (s < _view) {
      final at = d + s;
      out.add(_Slice(s, at, x, z, _route.elevationAt(at) - base));
      final spacing = s < 60 ? 5.0 : (s < 300 ? 15.0 : 60.0);
      var next = ((at / spacing).floor() + 1) * spacing - d;
      if (next - s < 0.5) next += spacing;
      final ds = next - s;
      angle = (angle + _route.bendAt(at + ds / 2) * math.pi / 180 * ds).clamp(
        -1.15,
        1.15,
      );
      x += math.sin(angle) * ds;
      z += math.cos(angle) * ds;
      s = next;
    }
    return out;
  }

  double _x(_Slice s, double lateral) =>
      _centerX + _focal * (s.x + lateral) / s.z;
  double _y(_Slice s, double height) =>
      _horizon - _focal * (s.height + height) / s.z;

  static Color _fog(Color c, double s) =>
      Color.lerp(c, _haze, (s / _view * 0.85).clamp(0.0, 0.85))!;

  static Color _groundColor(_Land land, bool alt) => switch (land) {
    _Land.meadow => alt ? const Color(0xFFBFD6A0) : const Color(0xFFC6DBA9),
    _Land.field => alt ? const Color(0xFFE6D9A2) : const Color(0xFFECE0AE),
    _Land.forest => alt ? const Color(0xFFA5C096) : const Color(0xFFABC59C),
    _Land.village => alt ? const Color(0xFFCADBB3) : const Color(0xFFD0DFBB),
    _Land.alpine => alt ? const Color(0xFFCFCFC2) : const Color(0xFFD6D6CA),
  };

  void _quad(
    Canvas canvas,
    _Slice near,
    _Slice far,
    double from,
    double to,
    Color color, {
    double? farTo,
    double nearRise = 0,
    double farRise = 0,
  }) {
    // The overlap with the nearer slice hides the seam between the two.
    _path
      ..reset()
      ..moveTo(_x(far, from), _y(far, 0))
      ..lineTo(_x(far, farTo ?? to), _y(far, farRise))
      ..lineTo(_x(near, to), _y(near, nearRise) + 1.5)
      ..lineTo(_x(near, from), _y(near, 0) + 1.5)
      ..close();
    canvas.drawPath(_path, _paint..color = color);
  }

  /// How far to the [side] the land has to go to fill the picture.
  double _reach(_Slice s, int side) =>
      math.max(30, s.z * (_centerX + 40) / _focal - side * s.x);

  void _paintSlice(Canvas canvas, _Slice near, _Slice far, double d) {
    final mid = (near.at + far.at) / 2;
    final alt = (mid / 30).floor().isEven;
    final end = _route.lengthM;
    for (final side in const [-1, 1]) {
      final reachNear = _reach(near, side), reachFar = _reach(far, side);
      final land = scenery._landAt(mid, side);
      final ground = _fog(_groundColor(land, alt), far.s);
      _quad(
        canvas,
        near,
        far,
        side * _verge,
        side * reachNear,
        ground,
        farTo: side * reachFar,
        nearRise: scenery._rise(near.at, side, reachNear),
        farRise: scenery._rise(far.at, side, reachFar),
      );
      _quad(
        canvas,
        near,
        far,
        0,
        side * _verge,
        _fog(_groundColor(_Land.meadow, !alt), far.s),
      );
    }
    _quad(
      canvas,
      near,
      far,
      -_roadHalf,
      _roadHalf,
      _fog(alt ? _road : _roadAlt, far.s),
    );
    if (far.s < 300) {
      final line = _fog(_line, far.s);
      _quad(canvas, near, far, -_roadHalf + 0.2, -_roadHalf + 0.35, line);
      _quad(canvas, near, far, _roadHalf - 0.35, _roadHalf - 0.2, line);
      if ((mid / 5).floor() % 3 == 0) {
        _quad(canvas, near, far, -0.08, 0.08, line);
      }
    }
    if (near.at < end && far.at >= end) _paintFinish(canvas, near, far, end);
    if (near.s < _objectView) _paintObjects(canvas, near, far);
  }

  /// The camera view of a point between two slices.
  _Slice _between(_Slice a, _Slice b, double at) {
    final f = (at - a.at) / (b.at - a.at);
    double mix(double p, double q) => p + (q - p) * f;
    return _Slice(
      mix(a.s, b.s),
      at,
      mix(a.x, b.x),
      mix(a.z, b.z),
      mix(a.height, b.height),
    );
  }

  void _paintObjects(Canvas canvas, _Slice near, _Slice far) {
    for (
      var n = (far.at / _objectEvery).ceil() - 1;
      n * _objectEvery >= near.at;
      n--
    ) {
      final p = _between(near, far, n * _objectEvery);
      if (p.s < 5 || p.s > _objectView) continue;
      for (final side in const [-1, 1]) {
        _paintObject(canvas, p, n, side);
      }
    }
    for (
      var n = (far.at / _postEvery).ceil() - 1;
      n * _postEvery >= near.at;
      n--
    ) {
      final p = _between(near, far, n * _postEvery);
      if (p.s < 4 || p.s > 200) continue;
      for (final side in const [-1, 1]) {
        final lateral = side * (_roadHalf + 0.8);
        _box(canvas, p, lateral, 0.07, 0, 1, _fog(_line, p.s));
        _box(canvas, p, lateral, 0.07, 0.7, 0.85, _fog(KkColors.ink, p.s));
      }
    }
  }

  void _paintObject(Canvas canvas, _Slice p, int n, int side) {
    final land = scenery._landAt(p.at, side);
    final chance = scenery.random(n, 50 + side);
    final density = switch (land) {
      _Land.forest => 0.95,
      _Land.meadow => 0.28,
      _Land.field => 0.08,
      _Land.village => 0.5,
      _Land.alpine => 0.2,
    };
    if (chance > density) return;
    final place = scenery.random(n, 60 + side);
    final size = scenery.random(n, 70 + side);
    final spread = land == _Land.forest ? 14.0 : 30.0;
    final lateral = side * (_verge + 2.5 + place * spread);
    final rise = scenery._rise(p.at, side, lateral.abs());
    if (land == _Land.village && size > 0.35) {
      _house(canvas, p, lateral + side * 5, rise, n, size);
    } else if (land == _Land.alpine) {
      _rock(canvas, p, lateral, rise, 0.8 + size * 2);
    } else if (land == _Land.forest ? place < 0.7 : size > 0.7) {
      _conifer(canvas, p, lateral, rise, 7 + size * 7);
    } else {
      _leafTree(canvas, p, lateral, rise, 5 + size * 4);
    }
  }

  void _box(
    Canvas canvas,
    _Slice p,
    double lateral,
    double half,
    double from,
    double to,
    Color color,
  ) => canvas.drawRect(
    Rect.fromLTRB(
      _x(p, lateral - half),
      _y(p, to),
      _x(p, lateral + half),
      _y(p, from),
    ),
    _paint..color = color,
  );

  /// Flat shape from (lateral, height) corners.
  void _shape(
    Canvas canvas,
    _Slice p,
    double lateral,
    double base,
    List<(double, double)> corners,
    Color color,
  ) {
    _path.reset();
    for (final (i, (dx, dy)) in corners.indexed) {
      final x = _x(p, lateral + dx), y = _y(p, base + dy);
      i == 0 ? _path.moveTo(x, y) : _path.lineTo(x, y);
    }
    _path.close();
    canvas.drawPath(_path, _paint..color = _fog(color, p.s));
  }

  void _conifer(Canvas canvas, _Slice p, double x, double base, double h) {
    final w = h * 0.24;
    const light = Color(0xFF5F8F67), dark = Color(0xFF4C7A56);
    _box(
      canvas,
      p,
      x,
      h * 0.03,
      base - 0.5,
      base + h * 0.2,
      _fog(const Color(0xFF7A6A58), p.s),
    );
    for (final (from, to, half) in [(0.15, 0.65, w), (0.42, 1.0, w * 0.72)]) {
      _shape(canvas, p, x, base, [
        (-half, h * from),
        (0, h * to),
        (half, h * from),
      ], light);
      _shape(canvas, p, x, base, [
        (0, h * to),
        (half, h * from),
        (half * 0.15, h * from),
      ], dark);
    }
  }

  void _leafTree(Canvas canvas, _Slice p, double x, double base, double h) {
    final w = h * 0.36;
    _box(
      canvas,
      p,
      x,
      h * 0.035,
      base - 0.5,
      base + h * 0.4,
      _fog(const Color(0xFF85735F), p.s),
    );
    _shape(canvas, p, x, base, [
      (-w, h * 0.55),
      (-w * 0.6, h * 0.9),
      (w * 0.1, h),
      (w * 0.8, h * 0.85),
      (w, h * 0.5),
      (w * 0.3, h * 0.28),
      (-w * 0.6, h * 0.32),
    ], const Color(0xFF8DB36B));
    _shape(canvas, p, x, base, [
      (w * 0.1, h),
      (w * 0.8, h * 0.85),
      (w, h * 0.5),
      (w * 0.3, h * 0.28),
    ], const Color(0xFF7AA25C));
  }

  void _rock(Canvas canvas, _Slice p, double x, double base, double h) {
    _shape(canvas, p, x, base, [
      (-h, -0.3),
      (-h * 0.6, h * 0.7),
      (h * 0.1, h),
      (h, h * 0.35),
      (h * 1.1, -0.3),
    ], const Color(0xFFB4B5B0));
    _shape(canvas, p, x, base, [
      (h * 0.1, h),
      (h, h * 0.35),
      (h * 1.1, -0.3),
      (h * 0.3, -0.3),
    ], const Color(0xFF9FA19D));
  }

  void _house(
    Canvas canvas,
    _Slice p,
    double x,
    double base,
    int n,
    double size,
  ) {
    final w = 3.5 + size * 2, h = 4 + size * 2;
    final roof = scenery.random(n, 80) < 0.7
        ? const Color(0xFFC07F67)
        : const Color(0xFF7C828A);
    _shape(canvas, p, x, base, [
      (-w, -1.5),
      (-w, h),
      (w, h),
      (w, -1.5),
    ], const Color(0xFFF4F0E8));
    _shape(canvas, p, x, base, [
      (-w * 1.12, h),
      (-w * 0.55, h * 1.55),
      (w * 0.55, h * 1.55),
      (w * 1.12, h),
    ], roof);
    for (final dx in [-w * 0.5, w * 0.5]) {
      _shape(canvas, p, x + dx, base, [
        (-0.6, h * 0.4),
        (-0.6, h * 0.7),
        (0.6, h * 0.7),
        (0.6, h * 0.4),
      ], const Color(0xFF8FA3AE));
    }
  }

  void _paintFinish(Canvas canvas, _Slice near, _Slice far, double end) {
    final p = _between(near, far, end);
    if (p.s < 3) return;
    const half = _roadHalf + 1;
    for (final x in const [-half, half]) {
      _box(canvas, p, x, 0.15, 0, 5.2, _fog(KkColors.ink, p.s));
    }
    _box(canvas, p, 0, half, 4.2, 5.2, _fog(KkColors.accent, p.s));
    // Chequered line across the road.
    for (var i = 0; i < 8; i++) {
      final x = -half + (i + 0.5) * half / 4;
      _box(
        canvas,
        p,
        x,
        half / 8,
        4.0,
        4.2,
        _fog(i.isEven ? KkColors.ink : KkColors.surface, p.s),
      );
    }
  }

  @override
  bool shouldRepaint(RouteScenePainter old) =>
      old.scenery != scenery || old.distance != distance;
}

/// A cross section of the road as seen from the rider: [s] metres ahead
/// along the road, at [at] on the route, [x] to the right, [z] straight
/// ahead and [height] above eye level.
class _Slice {
  const _Slice(this.s, this.at, this.x, this.z, this.height);
  final double s;
  final double at;
  final double x;
  final double z;
  final double height;
}
