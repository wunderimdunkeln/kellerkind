/// Draws the rider seen from behind in third person.
///
/// The figure is our own, in the spirit of French cartoon racers: a gaunt,
/// hunched body with a long nose on enormous legs. It is a small skeleton in
/// metres, posed by [RiderMotion] and projected with the camera of the road,
/// so it turns, tilts and climbs with it.
library;

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../scene_theme.dart';
import 'rider_motion.dart';

/// Where the camera sees the rider: a point on the road below the bike.
class RiderView {
  const RiderView({
    required this.focal,
    required this.center,
    required this.x,
    required this.height,
    required this.z,
    this.turn = 0,
    this.slope = 0,
  });
  final double focal;

  /// The vanishing point of the picture.
  final Offset center;

  /// Metres to the right of the camera, above it and ahead of it.
  final double x;
  final double height;
  final double z;

  /// Direction of the bike in radians, seen from the camera; right is
  /// positive.
  final double turn;

  /// Metres up per metre ahead.
  final double slope;
}

/// Colours of the figure in one theme.
class RiderLook {
  const RiderLook({
    required this.skin,
    required this.skinShade,
    required this.jersey,
    required this.jerseyShade,
    required this.band,
    required this.shorts,
    required this.shortsShade,
    required this.sock,
    required this.shoe,
    required this.cap,
    required this.frame,
    required this.metal,
    required this.tyre,
    required this.shadow,
    this.ink,
    this.tailLight = false,
  });
  final Color skin;
  final Color skinShade;
  final Color jersey;
  final Color jerseyShade;
  final Color band;
  final Color shorts;
  final Color shortsShade;
  final Color sock;
  final Color shoe;
  final Color cap;
  final Color frame;
  final Color metal;
  final Color tyre;
  final Color shadow;
  final Color? ink;
  final bool tailLight;

  static RiderLook of(RouteTheme theme) => switch (theme) {
    RouteTheme.clear => _clear,
    RouteTheme.belleville => _belleville,
    RouteTheme.night => _night,
  };

  static const _clear = RiderLook(
    skin: Color(0xFFE8BE9C),
    skinShade: Color(0xFFD3A582),
    jersey: Color(0xFFFF5A1F),
    jerseyShade: Color(0xFFDD4A14),
    band: Color(0xFFFFFFFF),
    shorts: Color(0xFF2B2F36),
    shortsShade: Color(0xFF1F2227),
    sock: Color(0xFFFFFFFF),
    shoe: Color(0xFF15171A),
    cap: Color(0xFFFFFFFF),
    frame: Color(0xFF2B7FB8),
    metal: Color(0xFFB9C0C7),
    tyre: Color(0xFF24272C),
    shadow: Color(0x40202830),
  );

  static const _belleville = RiderLook(
    skin: Color(0xFFE3B083),
    skinShade: Color(0xFFC58D60),
    jersey: Color(0xFFB4452A),
    jerseyShade: Color(0xFF8F3420),
    band: Color(0xFFEBD9A8),
    shorts: Color(0xFF3A322B),
    shortsShade: Color(0xFF2A241F),
    sock: Color(0xFFEBD9A8),
    shoe: Color(0xFF2A1F17),
    cap: Color(0xFFEBD9A8),
    frame: Color(0xFF3F7F78),
    metal: Color(0xFFA89A7C),
    tyre: Color(0xFF2F261E),
    shadow: Color(0x553A2A18),
    ink: Color(0xFF2A1D14),
  );

  static const _night = RiderLook(
    skin: Color(0xFF8A7A7C),
    skinShade: Color(0xFF6B6069),
    jersey: Color(0xFFA34A2C),
    jerseyShade: Color(0xFF7C3824),
    band: Color(0xFFD9E0EC),
    shorts: Color(0xFF141926),
    shortsShade: Color(0xFF0E121C),
    sock: Color(0xFFAFB8C8),
    shoe: Color(0xFF0B0E16),
    cap: Color(0xFFAFB8C8),
    frame: Color(0xFF3D5F86),
    metal: Color(0xFF6B7690),
    tyre: Color(0xFF07090F),
    shadow: Color(0x66000000),
    tailLight: true,
  );
}

/// A point in metres: right, up, ahead. The origin is on the road below the
/// bottom bracket.
class _P {
  const _P(this.x, this.y, this.z);
  final double x;
  final double y;
  final double z;

  _P operator +(_P o) => _P(x + o.x, y + o.y, z + o.z);
  _P operator -(_P o) => _P(x - o.x, y - o.y, z - o.z);
  _P operator *(double f) => _P(x * f, y * f, z * f);
  double get length => math.sqrt(x * x + y * y + z * z);

  static _P mix(_P a, _P b, double f) => a + (b - a) * f;

  /// Tilted to the right around the line where the tyres touch the road.
  _P tilted(double angle) {
    final c = math.cos(angle), s = math.sin(angle);
    return _P(x * c + y * s, y * c - x * s, z);
  }

  /// Turned to the right around the vertical axis.
  _P turned(double angle) {
    final c = math.cos(angle), s = math.sin(angle);
    return _P(x * c + z * s, y, z * c - x * s);
  }
}

/// A joint with the thickness of the body around it.
typedef _Ball = (_P, double);

class RiderPainter {
  RiderPainter(this.canvas, this.view, this.motion, this.look);

  final Canvas canvas;
  final RiderView view;
  final RiderMotion motion;
  final RiderLook look;

  static const _wheelRadius = 0.34;
  static const _rearHub = _P(0, _wheelRadius, -0.42);
  static const _frontHub = _P(0, _wheelRadius, 0.6);
  static const _bracket = _P(0, 0.29, 0);
  static const _crankLength = 0.17;
  static const _thigh = 0.47, _shank = 0.47;

  final Paint _fill = Paint();
  final Paint _line = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  /// What to draw, with its distance from the camera.
  final List<(double, VoidCallback)> _parts = [];

  late final double _sinTurn = math.sin(view.turn);
  late final double _cosTurn = math.cos(view.turn);

  /// The bike rocks under a standing rider, away from the pushing leg.
  late final double _bikeTilt =
      motion.lean -
      motion.push * (0.012 + 0.13 * motion.standing) -
      0.07 * motion.stopped;
  late final double _bodyTilt =
      motion.lean * 0.92 +
      motion.push * 0.02 * motion.standing -
      0.05 * motion.stopped;

  _P _bike(_P p) => p.tilted(_bikeTilt);
  _P _body(_P p) => p.tilted(_bodyTilt);

  double _depth(_P p) => view.z - p.x * _sinTurn + p.z * _cosTurn;
  double _scale(_P p) => view.focal / math.max(0.5, _depth(p));

  Offset _at(_P p) {
    final m = _scale(p);
    return Offset(
      view.center.dx + m * (view.x + p.x * _cosTurn + p.z * _sinTurn),
      view.center.dy - m * (view.height + p.y + p.z * view.slope),
    );
  }

  /// The distance that decides what hides what: along the line of sight, so
  /// the leg on the camera's side comes last.
  double _distance(_P p) {
    final x = view.x + p.x * _cosTurn + p.z * _sinTurn;
    final z = _depth(p);
    final y = view.height + p.y;
    return math.sqrt(x * x + y * y + z * z);
  }

  double get _inkWidth => 0.011 * view.focal / view.z;

  void paint() {
    _shadow();
    _wheels();
    _frame();
    _figure();
    _parts.sort((a, b) => b.$1.compareTo(a.$1));
    for (final (_, draw) in _parts) {
      draw();
    }
    if (look.tailLight) _tailLight();
  }

  void _add(_P where, VoidCallback draw, {double bias = 0}) =>
      _parts.add((_distance(where) + bias, draw));

  // ---- Shapes ----

  /// The outline around two circles, tapering from one to the other.
  static void _addTaper(Path path, Offset a, double ra, Offset b, double rb) {
    final d = b - a;
    final length = d.distance;
    if (length <= (ra - rb).abs() + 0.01) {
      path.addOval(
        ra > rb
            ? Rect.fromCircle(center: a, radius: ra)
            : Rect.fromCircle(center: b, radius: rb),
      );
      return;
    }
    final direction = d.direction;
    final open = math.acos((ra - rb) / length);
    path
      ..arcTo(
        Rect.fromCircle(center: a, radius: ra),
        direction + open,
        2 * math.pi - 2 * open,
        true,
      )
      ..arcTo(
        Rect.fromCircle(center: b, radius: rb),
        direction - open,
        2 * open,
        false,
      )
      ..close();
  }

  Path _chain(List<_Ball> balls, double grow) {
    final path = Path();
    var (p, r) = balls.first;
    var a = _at(p), ra = r * _scale(p) + grow;
    for (final (q, s) in balls.skip(1)) {
      final b = _at(q), rb = s * _scale(q) + grow;
      _addTaper(path, a, ra, b, rb);
      a = b;
      ra = rb;
    }
    return path;
  }

  /// A limb or another round shape along [balls]; with ink around it in a
  /// drawn theme.
  void _limb(List<_Ball> balls, Color color, {bool outlined = true}) {
    final ink = look.ink;
    if (ink != null && outlined) {
      canvas.drawPath(_chain(balls, _inkWidth), _fill..color = ink);
    }
    canvas.drawPath(_chain(balls, 0), _fill..color = color);
  }

  void _stroke(_P a, _P b, double width, Color color) {
    final p = _at(a), q = _at(b);
    final w = width * _scale(_P.mix(a, b, 0.5));
    final ink = look.ink;
    if (ink != null) {
      canvas.drawLine(
        p,
        q,
        _line
          ..color = ink
          ..strokeWidth = w + 1.6 * _inkWidth,
      );
    }
    canvas.drawLine(
      p,
      q,
      _line
        ..color = color
        ..strokeWidth = w,
    );
  }

  // ---- The bike ----

  void _shadow() {
    final path = Path();
    const points = 20;
    for (var i = 0; i < points; i++) {
      final a = i / points * 2 * math.pi;
      final p = _at(
        _P(
          0.12 + math.sin(_bodyTilt) * 0.7 + math.sin(a) * 0.3,
          0,
          0.08 + math.cos(a) * 0.85,
        ),
      );
      i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(path..close(), _fill..color = look.shadow);
  }

  void _wheels() {
    _wheel(_rearHub, 0);
    // The front wheel steers a little into the bend.
    _wheel(_frontHub, motion.lean * 0.25 + motion.push * -0.03);
  }

  void _wheel(_P hub, double steer) {
    _P rim(double angle, double radius) => _bike(
      hub +
          _P(
            0,
            math.cos(angle) * radius,
            math.sin(angle) * radius,
          ).turned(steer),
    );
    _add(_bike(hub), () {
      final path = Path();
      const points = 28;
      for (var i = 0; i < points; i++) {
        final p = _at(rim(i / points * 2 * math.pi, _wheelRadius - 0.014));
        i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
      }
      path.close();
      final m = _scale(_bike(hub));
      for (var i = 0; i < 9; i++) {
        final a = motion.wheel + i / 9 * 2 * math.pi;
        canvas.drawLine(
          _at(rim(a, 0.02)),
          _at(rim(a, _wheelRadius - 0.03)),
          _line
            ..color = look.metal
            ..strokeWidth = 0.004 * m,
        );
      }
      canvas.drawPath(
        path,
        _line
          ..color = look.tyre
          ..strokeWidth = 0.032 * m,
      );
    });
  }

  void _frame() {
    _P b(double x, double y, double z) => _bike(_P(x, y, z));
    final seat = b(0, 0.84, -0.17);
    final head = b(0, 0.84, 0.46), lower = b(0, 0.7, 0.49);
    final bracket = _bike(_bracket);
    void tube(_P p, _P q, double width, Color color, {double bias = 0}) =>
        _add(_P.mix(p, q, 0.5), () => _stroke(p, q, width, color), bias: bias);
    for (final x in const [-0.055, 0.055]) {
      tube(b(x, _wheelRadius, -0.42), bracket, 0.017, look.frame);
      tube(b(x, _wheelRadius, -0.42), b(0, 0.76, -0.16), 0.015, look.frame);
      tube(b(x, _wheelRadius, 0.6), lower, 0.018, look.frame);
    }
    tube(seat, bracket, 0.03, look.frame);
    tube(seat, head, 0.028, look.frame);
    tube(bracket, lower, 0.034, look.frame);
    tube(lower, head, 0.034, look.frame);
    // A bottle on the down tube.
    tube(b(0, 0.42, 0.17), b(0, 0.56, 0.33), 0.07, look.band, bias: -0.01);
    // Seat post and saddle.
    tube(seat, b(0, 0.93, -0.19), 0.026, look.metal);
    _add(
      b(0, 0.94, -0.2),
      () => _limb([
        (b(0, 0.94, -0.3), 0.06),
        (b(0, 0.945, -0.08), 0.025),
      ], look.shoe),
    );
    // Handlebar with drops, and the hoods where the hands lie.
    tube(head, b(0, 0.93, 0.52), 0.03, look.metal);
    tube(b(-0.21, 0.94, 0.54), b(0.21, 0.94, 0.54), 0.026, look.metal);
    for (final x in const [-0.21, 0.21]) {
      _add(b(x, 0.88, 0.58), () {
        final path = Path();
        for (final (i, p) in [
          b(x, 0.94, 0.54),
          b(x, 0.94, 0.63),
          b(x, 0.86, 0.65),
          b(x, 0.79, 0.59),
          b(x, 0.79, 0.5),
        ].indexed) {
          final q = _at(p);
          i == 0 ? path.moveTo(q.dx, q.dy) : path.lineTo(q.dx, q.dy);
        }
        canvas.drawPath(
          path,
          _line
            ..color = look.shoe
            ..strokeWidth = 0.028 * _scale(b(x, 0.88, 0.58)),
        );
      });
    }
    // Chainring.
    _add(b(0.06, 0.29, 0), () {
      final path = Path();
      for (var i = 0; i < 16; i++) {
        final a = i / 16 * 2 * math.pi;
        final q = _at(b(0.06, 0.29 + 0.09 * math.cos(a), 0.09 * math.sin(a)));
        i == 0 ? path.moveTo(q.dx, q.dy) : path.lineTo(q.dx, q.dy);
      }
      canvas.drawPath(path..close(), _fill..color = look.metal);
    });
  }

  /// Glows through everything, so it is drawn last.
  void _tailLight() {
    final p = _bike(const _P(0, 0.8, -0.23));
    final at = _at(p), m = _scale(p);
    canvas.drawCircle(
      at,
      0.22 * m,
      Paint()
        ..shader = ui.Gradient.radial(at, 0.22 * m, const [
          Color(0x99FF3020),
          Color(0x00FF3020),
        ]),
    );
    canvas.drawCircle(at, 0.024 * m, _fill..color = const Color(0xFFFF6A55));
  }

  // ---- The figure ----

  void _figure() {
    final m = motion;
    final stand = m.standing, stop = m.stopped;
    double pose(double seated, double standing, double stopped, double low) {
      final v = seated + (standing - seated) * stand + (low - seated) * m.tuck;
      return v + (stopped - v) * stop;
    }

    final bob = m.push.abs() * (0.008 + 0.03 * stand);
    final hip = _P(
      m.push * (0.012 + 0.05 * stand) - 0.03 * stop,
      pose(1.0, 1.09, 0.93, 1.0) - bob,
      pose(-0.2, 0.03, 0.03, -0.24),
    );
    // The back, from the hips over the hump to the shoulders.
    final lumbar = hip + _P(0, pose(0.2, 0.19, 0.22, 0.13), 0.05);
    final hump =
        hip +
        _P(
          -m.push * 0.01,
          pose(0.35, 0.35, 0.42, 0.2),
          pose(0.18, 0.2, 0.08, 0.26),
        );
    final chest =
        hip +
        _P(
          -m.push * (0.01 + 0.03 * stand),
          pose(0.38, 0.41, 0.52, 0.17),
          pose(0.35, 0.36, 0.2, 0.46),
        );
    _P b(_P p) => _body(p);

    _torso(b(hip), b(lumbar), b(hump), b(chest));
    for (final side in const [-1, 1]) {
      final shoulder = b(chest + _P(side * 0.14, 0.01, 0));
      _arm(side, shoulder);
      _leg(side, b(hip + _P(side * 0.085, -0.01, 0.01)));
    }
    _head(chest + _P(0, 0.05, 0.05));
  }

  void _torso(_P hip, _P lumbar, _P hump, _P chest) {
    _P side(_P p, double x) => p + _P(x, 0, 0);
    _add(hip, () {
      _limb([(side(hip, -0.05), 0.112), (side(hip, 0.05), 0.112)], look.shorts);
    }, bias: -0.05);
    _add(_P.mix(hip, chest, 0.55), () {
      final balls = [
        (hip + const _P(0, 0.06, 0), 0.095),
        (lumbar, 0.086),
        (hump, 0.115),
        (chest, 0.1),
        (side(chest, -0.12), 0.062),
        (side(chest, 0.12), 0.062),
      ];
      _limb(balls, look.jersey);
      // Shade on one side and a band across, cut to the shape of the back.
      canvas
        ..save()
        ..clipPath(_chain(balls, 0));
      canvas.drawPath(
        _chain([
          (side(hip, 0.11), 0.07),
          (side(lumbar, 0.11), 0.075),
          (side(hump, 0.14), 0.08),
          (side(chest, 0.2), 0.08),
        ], 0),
        _fill..color = look.jerseyShade,
      );
      final low = _P.mix(lumbar, hump, 0.25), high = _P.mix(lumbar, hump, 0.75);
      final a = _at(side(low, -0.3)), b = _at(side(low, 0.3));
      final c = _at(side(high, 0.3)), d = _at(side(high, -0.3));
      final sag = (a - d) * 0.35;
      canvas.drawPath(
        Path()
          ..moveTo(a.dx, a.dy)
          ..quadraticBezierTo(
            (a.dx + b.dx) / 2 + sag.dx,
            (a.dy + b.dy) / 2 + sag.dy,
            b.dx,
            b.dy,
          )
          ..lineTo(c.dx, c.dy)
          ..quadraticBezierTo(
            (c.dx + d.dx) / 2 + sag.dx,
            (c.dy + d.dy) / 2 + sag.dy,
            d.dx,
            d.dy,
          )
          ..close(),
        _fill..color = look.band,
      );
      canvas.restore();
    });
  }

  /// The middle joint of two bones between [from] and [to], bent towards
  /// [towards]. Pulls a target out of reach closer.
  static (_P, _P) _bend(_P from, _P to, double a, double b, _P towards) {
    var d = to - from;
    var length = d.length;
    final most = (a + b) * 0.998;
    if (length > most) {
      d = d * (most / length);
      length = most;
    }
    final along = (a * a - b * b + length * length) / (2 * length);
    final out = math.sqrt(math.max(0, a * a - along * along));
    final dir = d * (1 / length);
    final dot = towards.x * dir.x + towards.y * dir.y + towards.z * dir.z;
    var side = towards - dir * dot;
    side = side * (1 / math.max(1e-6, side.length));
    return (from + dir * along + side * out, from + d);
  }

  void _arm(int side, _P shoulder) {
    final hand = _bike(_P(side * 0.21, 0.975, 0.61));
    final (elbow, wrist) = _bend(
      shoulder,
      hand,
      0.31,
      0.3,
      _P(side * 0.8, -0.6, -0.2),
    );
    final skin = side < 0 ? look.skin : look.skinShade;
    _add(
      _P.mix(elbow, wrist, 0.5),
      () => _limb([
        (elbow, 0.028),
        (_P.mix(elbow, wrist, 0.35), 0.031),
        (wrist, 0.021),
        (wrist + const _P(0, 0, 0.05), 0.03),
      ], skin),
    );
    _add(_P.mix(shoulder, elbow, 0.5), () {
      _limb([(shoulder, 0.034), (elbow, 0.027)], skin);
      _limb([
        (shoulder, 0.055),
        (_P.mix(shoulder, elbow, 0.45), 0.046),
      ], side < 0 ? look.jersey : look.jerseyShade);
    });
  }

  void _leg(int side, _P hip) {
    final angle = motion.crank + (side < 0 ? math.pi : 0);
    final crankEnd =
        _bracket +
        _P(
          side * 0.1,
          math.cos(angle) * _crankLength,
          math.sin(angle) * _crankLength,
        );
    final pedal = crankEnd + _P(side * 0.05, 0, 0);
    // The heel drops while pushing and lifts on the way up.
    final tip = 0.32 - 0.22 * math.sin(angle);
    final onPedal = _bike(
      pedal + _P(0, 0.05 + 0.13 * math.sin(tip) + 0.03, -0.13 * math.cos(tip)),
    );
    final toeOnPedal = _bike(pedal + const _P(0, 0.035, 0.05));
    // The left foot goes to the ground when the bike stops.
    final down = side < 0 ? motion.stopped : 0.0;
    final ground = _P.mix(onPedal, const _P(-0.3, 0.1, 0.02), down);
    final toe = _P.mix(toeOnPedal, const _P(-0.33, 0.03, 0.2), down);
    final (knee, ankle) = _bend(
      hip,
      ground,
      _thigh,
      _shank,
      _P(side * 0.16, 0.25, 1),
    );
    final near = side < 0;
    final skin = near ? look.skin : look.skinShade;
    final shorts = near ? look.shorts : look.shortsShade;

    _add(
      _bike(crankEnd),
      () => _stroke(
        _bike(_bracket + _P(side * 0.1, 0, 0)),
        _bike(crankEnd),
        0.024,
        look.metal,
      ),
    );
    _add(
      _bike(pedal),
      () => _stroke(
        _bike(crankEnd),
        _bike(crankEnd + _P(side * 0.1, 0, 0)),
        0.03,
        look.shoe,
      ),
      bias: 0.02,
    );
    // The foot, the mighty calf …
    final behind = const _P(0, 0, -1);
    _add(_P.mix(knee, ankle, 0.6), () {
      final calf = _P.mix(knee, ankle, 0.34) + behind * 0.045;
      _limb([
        (knee, 0.05),
        (calf, 0.1),
        (_P.mix(knee, ankle, 0.68), 0.04),
        (ankle, 0.027),
      ], skin);
      // The muscle, as a line in the drawing.
      if (look.ink case final ink?) {
        final a = _at(calf + _P(side * -0.012, 0.07, -0.05));
        final b = _at(calf + _P(side * 0.012, -0.02, -0.05));
        final c = _at(calf + _P(side * -0.014, -0.1, -0.04));
        canvas.drawPath(
          Path()
            ..moveTo(a.dx, a.dy)
            ..quadraticBezierTo(b.dx, b.dy, c.dx, c.dy),
          _line
            ..color = ink
            ..strokeWidth = _inkWidth * 0.7,
        );
      }
      _limb([(_P.mix(knee, ankle, 0.76), 0.035), (ankle, 0.031)], look.sock);
      _limb([
        (ankle + _P(0, -0.035, -0.035), 0.034),
        (toe, 0.036),
        (toe + (toe - ankle) * 0.25, 0.026),
      ], look.shoe);
    });
    // … and the thigh in its shorts.
    _add(_P.mix(hip, knee, 0.45), () {
      final muscle = _P.mix(hip, knee, 0.42);
      _limb([
        (hip, 0.1),
        (muscle, 0.118),
        (_P.mix(hip, knee, 0.8), 0.07),
        (knee, 0.056),
      ], skin);
      _limb([
        (hip, 0.108),
        (muscle, 0.125),
        (_P.mix(hip, knee, 0.62), 0.102),
      ], shorts);
    });
  }

  void _head(_P neck) {
    final m = motion;
    // Looks into the bend, or around; nods along with hard work.
    final turn = m.glance + m.lean * 0.9;
    final nod = 0.016 * m.turning * math.cos(2 * m.crank) * (0.4 + m.effort);
    final center = neck + _P(0, 0.17 - 0.03 * m.tuck + nod, 0.07);
    // The head stays more upright than the body in a bend.
    final upright = -m.lean * 0.45;
    final pivot = _body(center);
    _P h(double x, double y, double z) =>
        pivot + _P(x, y, z).tilted(_bodyTilt + upright).turned(turn);

    _add(_body(neck), () {
      _limb([
        (_body(neck + const _P(0, -0.02, -0.02)), 0.05),
        (h(0, -0.05, -0.02), 0.043),
      ], look.skinShade);
    }, bias: 0.03);
    _add(h(0, 0, 0.04), () {
      _limb([
        (h(0, 0.05, -0.005), 0.083),
        (h(0, -0.03, 0.02), 0.066),
        (h(0, -0.13, 0.06), 0.038),
      ], look.skin);
    });
    // The nose, longer than any helmet test allows.
    _add(h(0, -0.02, 0.17), () {
      _limb([
        (h(0, 0.025, 0.075), 0.02),
        (h(0, -0.005, 0.19), 0.027),
        (h(0, -0.055, 0.29), 0.022),
      ], look.skin);
    });
    for (final side in const [-1, 1]) {
      _add(h(side * 0.09, 0.0, -0.01), () {
        _limb([
          (h(side * 0.093, 0.03, -0.015), 0.034),
          (h(side * 0.08, -0.035, -0.005), 0.02),
        ], side < 0 ? look.skin : look.skinShade);
      });
      _eye(side, h);
    }
    // The cap with its small peak turned up.
    _add(h(0, 0.1, -0.01), () {
      final dome = [(h(0, 0.085, 0.03), 0.082), (h(0, 0.1, -0.025), 0.088)];
      _limb(dome, look.cap);
      _limb(
        [(h(0, 0.17, 0.05), 0.014), (h(0, 0.16, -0.09), 0.014)],
        look.jersey,
        outlined: false,
      );
    }, bias: -0.03);
    _add(h(0, 0.09, 0.13), () {
      _limb([
        (h(-0.045, 0.085, 0.1), 0.014),
        (h(-0.03, 0.105, 0.165), 0.011),
        (h(0.03, 0.105, 0.165), 0.011),
        (h(0.045, 0.085, 0.1), 0.014),
      ], look.cap);
    });
  }

  /// Tired eyes with heavy lids, if they look towards the camera.
  void _eye(int side, _P Function(double, double, double) h) {
    final eye = h(side * 0.055, 0.02, 0.062);
    final out = h(side * 0.095, 0.02, 0.1) - eye;
    final towardsX = view.x + eye.x * _cosTurn + eye.z * _sinTurn;
    final towardsZ = _depth(eye);
    final facing =
        (out.x * _cosTurn + out.z * _sinTurn) * towardsX +
        (out.z * _cosTurn - out.x * _sinTurn) * towardsZ;
    if (facing > 0) return;
    _add(eye, () {
      final at = _at(eye), m = _scale(eye);
      canvas
        ..drawCircle(at, 0.024 * m, _fill..color = look.band)
        ..drawCircle(
          at + Offset(side * 0.006 * m, 0.006 * m),
          0.009 * m,
          _fill..color = look.shoe,
        )
        ..drawArc(
          Rect.fromCircle(center: at, radius: 0.025 * m),
          math.pi,
          math.pi,
          true,
          _fill..color = look.skinShade,
        );
    }, bias: -0.1);
  }
}
