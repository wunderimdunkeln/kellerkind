/// The road ahead, drawn from the route's elevation and bends.
///
/// Where the real surroundings are known (`RouteEnvironment`), they are drawn
/// in simple shapes: land, water, roads, buildings and the mountains on the
/// horizon. Elsewhere hills, fields, trees and houses come from a hash of the
/// route and the position, so the same place looks the same on every ride. A
/// frame is some hundred flat shapes, painted 30 times a second while the
/// bike moves and not at all while it stands.
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../player/workout_player.dart' show PlayerState;
import '../../routes/environment/route_environment.dart';
import '../../routes/route_plan.dart';
import '../../routes/route_player.dart';
import '../../routes/route_profile.dart';
import '../../theme/tokens.dart';
import 'rider/rider_motion.dart';
import 'rider/rider_painter.dart';
import 'rider/route_camera.dart';
import 'route_scenery.dart';
import 'scene_theme.dart';

export 'rider/route_camera.dart' show RouteCamera;
export 'route_scenery.dart' show RouteScenery;
export 'scene_theme.dart' show RouteTheme;

part 'scene_houses.dart';
part 'scene_order.dart';
part 'scene_sixties.dart';
part 'scene_styles.dart';

/// Shows the road at the position of [player] and moves along with it.
class RouteScene extends StatefulWidget {
  const RouteScene({
    super.key,
    required this.player,
    this.environment,
    this.theme = RouteTheme.clear,
    this.camera = RouteCamera.firstPerson,
  });
  final RoutePlayer player;
  final RouteTheme theme;
  final RouteCamera camera;

  /// The real surroundings; null draws an invented landscape.
  final RouteEnvironment? environment;

  @override
  State<RouteScene> createState() => _RouteSceneState();
}

class _RouteSceneState extends State<RouteScene> {
  static const _frame = Duration(milliseconds: 33);

  late final RouteScenery _scenery = RouteScenery(
    widget.player.route,
    widget.environment,
  );
  late final ValueNotifier<double> _shown = ValueNotifier(
    widget.player.distance,
  );
  final RiderMotion _motion = RiderMotion();
  final Stopwatch _clock = Stopwatch();
  Timer? _timer;

  /// Where the rider is by now: the last place from the player, moved on at
  /// the current speed since.
  late double _real = widget.player.distance;
  late double _reported = widget.player.distance;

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
    _motion.dispose();
    super.dispose();
  }

  bool get _moving =>
      widget.player.state == PlayerState.running && widget.player.speedMs > 0;

  /// Frames only run while there is something moving, and after a stop until
  /// the rider has put a foot down.
  void _update() {
    if (widget.player.distance != _reported) {
      _reported = _real = widget.player.distance;
    }
    if (_moving && _timer == null) {
      _clock
        ..reset()
        ..start();
      _timer = Timer.periodic(_frame, (_) => _advance());
    } else if (!_moving) {
      _shown.value = widget.player.distance;
    }
  }

  /// The player only moves four times a second. In between the picture
  /// rolls on at the current speed and is pulled gently to the real place.
  void _advance() {
    final p = widget.player;
    final dt = _clock.elapsedMicroseconds / 1e6;
    _clock.reset();
    if (_moving) {
      _real += p.speedMs * dt;
      final next = _shown.value + p.speedMs * dt;
      final error = _real - next;
      _shown.value = error.abs() > 20 ? _real : next + error * 0.05;
    }
    final metrics = p.readMetrics();
    _motion.advance(
      dt,
      riding: p.state == PlayerState.running,
      speed: p.speedMs,
      grade: p.route.gradeAt(_shown.value),
      curvature: _scenery.curvatureAt(_shown.value),
      ftp: p.ftp,
      power: metrics.power,
      cadence: metrics.cadence,
    );
    if (!_moving && _motion.settled) {
      _timer?.cancel();
      _timer = null;
    }
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      painter: RouteScenePainter(
        _scenery,
        _shown,
        theme: widget.theme,
        camera: widget.camera,
        motion: _motion,
      ),
      size: Size.infinite,
      child: widget.environment == null
          ? null
          : Align(
              // Upright at the edge, where no tile covers it by default.
              alignment: Alignment.centerRight,
              child: ListenableBuilder(
                listenable: widget.environment!,
                builder: (context, _) => widget.environment!.isEmpty
                    ? const SizedBox()
                    : const RotatedBox(quarterTurns: 3, child: MapCredit()),
              ),
            ),
    ),
  );
}

/// Naming the source is a condition of the map data's licence.
class MapCredit extends StatelessWidget {
  const MapCredit({super.key});

  static const text = '© OpenMapTiles © OpenStreetMap-Mitwirkende';

  @override
  Widget build(BuildContext context) => const ColoredBox(
    color: Color(0xB3FFFFFF),
    child: Padding(
      padding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      child: Text(text, style: TextStyle(fontSize: 10, color: KkColors.ink)),
    ),
  );
}

class RouteScenePainter extends CustomPainter {
  RouteScenePainter(
    this.scenery,
    this.distance, {
    this.theme = RouteTheme.clear,
    this.camera = RouteCamera.firstPerson,
    this.motion,
  }) : _look = theme.look,
       super(
         repaint: Listenable.merge([distance, motion, scenery.environment]),
       );

  final RouteScenery scenery;
  final RouteTheme theme;
  final RouteCamera camera;

  /// Moves the figure and the eyes; null is a still picture.
  final RiderMotion? motion;
  final SceneLook _look;

  /// Collects what is painted, for tests.
  @visibleForTesting
  PaintedFaces? painted;

  /// Position on the route in metres; the picture follows it.
  final ValueNotifier<double> distance;

  static const _cameraHeight = 2.4;

  /// In third person: how far the camera is behind the rider and above the
  /// road, and how far to the left of the rider, so the road ahead stays
  /// in view.
  static const _behind = 5.2;
  static const _behindHeight = 2.0;

  /// Height of the horizon in the picture, from the top. Higher in third
  /// person, so the tiles at the bottom do not cover the rider's legs.
  static const _level = 0.44, _behindLevel = 0.36;
  static const _behindSide = -1.35;
  static const _verge = EnvironmentSection.verge;
  static const _view = 900.0;

  /// Metres of road behind the eyes that are drawn too: after a hairpin they
  /// come back into the picture.
  static const _past = 300.0;

  /// What is closer to the eyes than this, or behind them, is cut off.
  static const _near = 0.8;

  /// How far the eyes look along the road, so the view turns into a bend a
  /// little before the bike does.
  static const _lookAhead = 6.0;
  static const _objectView = 330.0;
  static const _objectEvery = 11.0;
  static const _postEvery = 50.0;

  final Paint _paint = Paint();
  final Path _path = Path();

  // Set per frame.
  double _focal = 0;
  double _centerX = 0;
  double _horizon = 0;

  /// Where the eyes are on the map and how high, and the direction they look.
  double _eyeNorth = 0, _eyeEast = 0;
  double _eyeLevel = 0;
  double _heading = 0;
  double _aheadNorth = 1, _aheadEast = 0;

  /// One pixel of a picture 1080 pixels high, for line widths.
  double _unit = 1;

  RouteProfile get _route => scenery.route;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final third = camera == RouteCamera.thirdPerson;
    final m = motion;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    if (_look.drawn) canvas.save();
    final picture = size;
    final roll = m == null
        ? 0.0
        : third
        ? m.lean * 0.12
        : m.eyeRoll;
    // Tilting the picture would leave its corners empty, so it is drawn
    // larger by what the tilt needs.
    final margin = Offset(
      size.height / 2 * math.sin(roll.abs()),
      size.width / 2 * math.sin(roll.abs()),
    );
    if (roll != 0) {
      canvas
        ..translate(size.width / 2, size.height / 2)
        ..rotate(-roll)
        ..translate(-size.width / 2 - margin.dx, -size.height / 2 - margin.dy);
      size = Size(size.width + margin.dx * 2, size.height + margin.dy * 2);
    }
    // The place of the camera on the route.
    final d = distance.value - (third ? _behind : 0);
    _placeEyes(
      d,
      side: third
          ? _riderSide(distance.value) + _behindSide
          : (m?.eyeSide ?? 0),
      height: third ? _behindHeight : _cameraHeight + (m?.eyeUp ?? 0),
      turn: third ? 0 : (m?.eyeTurn ?? 0),
    );
    _focal = picture.height * 0.95;
    _centerX = size.width / 2;
    _unit = picture.height / 1080;
    // The view follows the slope halfway: a climb still rises ahead and a
    // descent drops away, but the road stays in the picture.
    final ahead =
        (_route.elevationAt(d + 40) - _route.elevationAt(d)) / 40 * 0.5;
    _horizon =
        picture.height * (third ? _behindLevel : _level) +
        margin.dy +
        _focal * ahead;

    _paintBackground(canvas, size, d);
    _paintSurroundings(canvas, d);
    if (_look.night) _paintHeadlight(canvas, d);
    if (third) _paintRider(canvas);
    if (_look.drawn) {
      // The dark corners belong to the picture and do not tilt with it.
      canvas.restore();
      _paintVignette(canvas, picture);
    }
    canvas.restore();
  }

  void _paintRider(Canvas canvas) {
    final at = distance.value;
    final p = _pointAt(at).beside(_riderSide(at));
    RiderPainter(
      canvas,
      RiderView(
        focal: _focal,
        center: Offset(_centerX, _horizon),
        x: p.x,
        height: p.height,
        z: p.z,
        turn: scenery.headingAt(at) - _heading,
        slope: _route.gradeAt(at) / 100,
      ),
      motion ?? RiderMotion.riding(),
      RiderLook.of(theme),
    ).paint();
  }

  void _paintBackground(Canvas canvas, Size size, double d) {
    final sky = Rect.fromLTRB(0, 0, size.width, math.max(1, _horizon));
    canvas.drawRect(
      sky,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [_look.sky, _look.horizon ?? _look.haze],
        ).createShader(sky),
    );
    final heading = _heading;
    if (_look.night) _paintNightSky(canvas, size, heading);
    if (scenery.sectionAt(d) != null) {
      _skyline(canvas, size, d, heading, _look.ridgeFar, far: true);
      if (_look.drawn) _paintTowers(canvas, d, heading);
      _skyline(canvas, size, d, heading, _look.hillsNear, far: false);
      return;
    }
    _ridge(canvas, size, heading, 40, 0.13, 0.9, _look.ridgeFar);
    _ridge(canvas, size, heading, 41, 0.065, 1.7, _look.ridgeNear);
    canvas.drawRect(
      Rect.fromLTRB(0, _horizon - 1, size.width, size.height),
      _plain(),
    );
  }

  /// Colour of the ground wherever no piece of it is painted: hazy at the
  /// horizon and clear close by.
  Paint _plain() {
    double below(double away) => _focal * _cameraHeight / away;
    return Paint()
      ..shader = ui.Gradient.linear(
        Offset(0, _horizon),
        Offset(0, _horizon + below(15)),
        [
          _fog(_look.ground, _view),
          _fog(_look.ground, 90),
          _fog(_look.ground, 15),
        ],
        [0, below(90) / below(15), 1],
      );
  }

  /// The real hills around, turning with the road. Below eye level, as seen
  /// from a mountain road, the land in front of them drops away too.
  void _skyline(
    Canvas canvas,
    Size size,
    double d,
    double heading,
    Color color, {
    required bool far,
  }) {
    const step = 2 * math.pi / EnvironmentSection.skylineDirections;
    final half = math.min(math.atan(size.width / 2 / _focal) + step * 2, 1.4);
    final first = ((heading - half) / step).floor();
    final last = ((heading + half) / step).ceil();
    final ground = Path()..moveTo(-1, size.height);
    _path
      ..reset()
      ..moveTo(-1, size.height);
    for (var i = first; i <= last; i++) {
      // Like everything else in the picture, or the hills would slide along
      // behind the houses in a bend.
      final turn = (i * step - heading).clamp(-1.5, 1.5);
      final x = _centerX + _focal * math.tan(turn);
      var rise = scenery.skylineAt(d, i * step, far: far) / math.cos(turn);
      // Drawn mountains are steeper than real ones.
      if (_look.drawn && far && rise > 0) rise *= 1.35;
      _path.lineTo(x, _horizon - _focal * rise);
      ground.lineTo(x, _horizon - _focal * math.min(0, rise));
    }
    _path
      ..lineTo(size.width + 1, size.height)
      ..close();
    canvas.drawPath(_path, _paint..color = color);
    if (_look.drawn) _inkRidge(canvas, size, color);
    if (far) return;
    ground
      ..lineTo(size.width + 1, size.height)
      ..close();
    canvas.drawPath(ground, _plain());
  }

  /// An invented mountain silhouette that turns with the road.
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
      final x =
          _centerX + _focal * math.tan((i * step - heading).clamp(-1.5, 1.5));
      final h = 0.55 + 0.45 * scenery.wave(i * step * detail * 4, purpose);
      final jag = 0.75 + 0.25 * scenery.random(i, purpose);
      _path.lineTo(x, _horizon - 1080 * _unit * height * h * jag);
    }
    _path
      ..lineTo(size.width + 1, _horizon + 1)
      ..close();
    canvas.drawPath(_path, _paint..color = color);
    if (_look.drawn) _inkRidge(canvas, size, color);
  }

  void _placeEyes(
    double d, {
    required double side,
    required double height,
    required double turn,
  }) {
    final (north, east) = scenery.plan.placeAt(d, side);
    _eyeNorth = north;
    _eyeEast = east;
    _eyeLevel = _route.elevationAt(d) + height;
    _heading = scenery.headingAt(d + _lookAhead) + turn;
    _aheadNorth = math.cos(_heading);
    _aheadEast = math.sin(_heading);
  }

  /// A place on the map as seen by the eyes.
  _Slice _seen(MapPoint place, double elevation) {
    final n = place.$1 - _eyeNorth, e = place.$2 - _eyeEast;
    return _Slice(
      math.sqrt(n * n + e * e),
      0,
      e * _aheadNorth - n * _aheadEast,
      n * _aheadNorth + e * _aheadEast,
      elevation - _eyeLevel,
    );
  }

  /// How far a place is in front of the eyes.
  double _depth(MapPoint place) =>
      (place.$1 - _eyeNorth) * _aheadNorth + (place.$2 - _eyeEast) * _aheadEast;

  /// The middle of the road at a place on the route.
  _Slice _pointAt(double at) {
    final (rn, re) = scenery.plan.roadAt(at);
    final (dn, de) = scenery.plan.forwardAt(at);
    final n = rn - _eyeNorth, e = re - _eyeEast;
    return _Slice(
      math.sqrt(n * n + e * e),
      at,
      e * _aheadNorth - n * _aheadEast,
      n * _aheadNorth + e * _aheadEast,
      _route.elevationAt(at) - _eyeLevel,
      // One metre to the right of the road.
      dn * _aheadNorth + de * _aheadEast,
      dn * _aheadEast - de * _aheadNorth,
    );
  }

  /// Where the ground [lateral] metres beside the road is in the picture
  /// painted last.
  @visibleForTesting
  Offset placeOf(double at, double lateral, [double height = 0]) {
    final p = _pointAt(at).beside(lateral);
    return Offset(_x(p, 0), _y(p, height));
  }

  /// [aside] metres to the right of [s] in the picture.
  double _x(_Slice s, double aside) =>
      _centerX + _focal * (s.x + aside) / math.max(s.z, 0.3);
  double _y(_Slice s, double height) =>
      _horizon - _focal * (s.height + height) / math.max(s.z, 0.3);

  /// Whether all of these lie behind the eyes or beside the picture. [room] is
  /// how far they reach around their places.
  bool _outside(List<_Slice> places, [double room = 0]) {
    final half = _centerX / _focal;
    var behind = true, left = true, right = true;
    for (final p in places) {
      if (p.z + room > _near) behind = false;
      if (p.x + room > -half * p.z) left = false;
      if (p.x - room < half * p.z) right = false;
    }
    return behind || left || right;
  }

  /// The part of a face that lies in front of the eyes, in the picture.
  List<Offset> _clipped(List<_Slice> face) {
    final out = <Offset>[];
    var last = face.last;
    for (final p in face) {
      if ((p.z > _near) != (last.z > _near)) {
        final cut = last.mix(p, (_near - last.z) / (p.z - last.z));
        out.add(Offset(_x(cut, 0), _y(cut, 0)));
      }
      if (p.z > _near) out.add(Offset(_x(p, 0), _y(p, 0)));
      last = p;
    }
    return out;
  }

  /// Fills a piece of ground or a wall. It is drawn a little larger than it
  /// is, so no seam shows to the next one.
  void _fillFace(Canvas canvas, List<_Slice> face, Color color) {
    final points = _clipped(face);
    if (points.length < 3) return;
    var middle = Offset.zero;
    for (final p in points) {
      middle += p / points.length.toDouble();
    }
    _path
      ..reset()
      ..addPolygon([
        for (final p in points)
          () {
            final out = p - middle, length = out.distance;
            return length < 0.5 ? p : p + out * (0.9 / length);
          }(),
      ], true);
    canvas.drawPath(_path, _paint..color = color);
  }

  Color _fog(Color c, double s) =>
      Color.lerp(c, _look.haze, (s / _view * 0.85).clamp(0.0, 0.85))!;

  Color _groundColor(InventedLand land, bool alt) => switch (land) {
    InventedLand.meadow => _landColor(Land.meadow, alt),
    InventedLand.field => _landColor(Land.field, alt),
    InventedLand.forest => _landColor(Land.forest, alt),
    InventedLand.village => alt ? _look.village.$1 : _look.village.$2,
    InventedLand.alpine => _landColor(Land.rock, alt),
  };

  void _quad(
    Canvas canvas,
    _Slice near,
    _Slice far,
    double from,
    double to,
    Color color,
  ) => _patch(canvas, near, far, (from, 0), (to, 0), (from, 0), (to, 0), color);

  /// Colours alternate every 30 m, which makes the speed visible.
  bool _alternate(_Slice near, _Slice far) {
    // Whole pieces between points of the route.
    final step = _route.stepM, every = math.max(1, (30 / step).round());
    return ((near.at + far.at) / 2 / step / every).floor().isEven;
  }

  void _paintRoad(Canvas canvas, _Slice near, _Slice far) {
    if (_look.drawn) {
      return _paintBrokenRoad(canvas, near, far);
    }
    final alt = _alternate(near, far);
    final mid = (near.at + far.at) / 2;
    final a = _roadHalf(near.at), b = _roadHalf(far.at);
    // From [left] to [right], measured from the edges of the road.
    void along(double side, double left, double right, Color color) => _patch(
      canvas,
      near,
      far,
      (side * a + left, 0),
      (side * a + right, 0),
      (side * b + left, 0),
      (side * b + right, 0),
      color,
    );
    _patch(
      canvas,
      near,
      far,
      (-a, 0),
      (a, 0),
      (-b, 0),
      (b, 0),
      _fog(alt ? _look.road : _look.roadAlt, far.s),
    );
    if (far.s < 300) {
      final line = _fog(_look.line, far.s);
      // Lanes and paths have no lines, narrow roads none in the middle.
      if (a > 2.1) {
        along(-1, 0.2, 0.35, line);
        along(1, -0.35, -0.2, line);
      }
      if (a > 2.6 && (mid / 5).floor() % 3 == 0) {
        _quad(canvas, near, far, -0.08, 0.08, line);
      }
    }
  }

  double _roadHalf(double at) => scenery.roadHalfAt(at);

  /// Where the rider is across the road: keeps right, but on a narrow lane
  /// away from its broken edge.
  double _riderSide(double at) => math.min(0.95, (_roadHalf(at) - 0.55) * 0.4);

  // ---- The real surroundings ----

  static const _lineView = 420.0;
  static const _buildingView = 450.0;

  /// Closer than this, things are drawn with details.
  static const _detailView = 130.0;

  Color _landColor(Land land, bool alt) {
    final (a, b) = _look.land[land]!;
    return alt ? a : b;
  }

  static bool _isCanopy(Land land, int strip) =>
      land == Land.forest && strip >= RouteScenery.canopyStrip;

  /// A piece of ground (or a wall) between four corners, each given as metres
  /// beside the road and height.
  void _patch(
    Canvas canvas,
    _Slice near,
    _Slice far,
    (double, double) nearIn,
    (double, double) nearOut,
    (double, double) farIn,
    (double, double) farOut,
    Color color,
  ) => _fillFace(canvas, [
    far.beside(farIn.$1, farIn.$2),
    far.beside(farOut.$1, farOut.$2),
    near.beside(nearOut.$1, nearOut.$2),
    near.beside(nearIn.$1, nearIn.$2),
  ], color);

  /// The first row of a forest beside the road: a wall with treetops.
  void _forestEdge(
    Canvas canvas,
    _Slice near,
    _Slice far,
    double lateral,
    double nearGround,
    double farGround,
  ) {
    const height = RouteScenery.canopyHeight, spacing = 5.0;
    Offset at(double f, double up) {
      final p = _pointAt(near.at + (far.at - near.at) * f).beside(lateral);
      return Offset(
        _x(p, 0),
        _y(p, nearGround + (farGround - nearGround) * f + up),
      );
    }

    final trees = far.s > 300
        ? 1
        : math.max(1, ((far.at - near.at) / spacing).round());
    final first = (near.at / spacing).round();
    _path
      ..reset()
      ..addPolygon([
        at(0, 0),
        for (var i = 0; i < trees; i++) ...[
          at(i / trees, height - 0.5),
          at(
            (i + 0.5) / trees,
            height + 1 + 3 * scenery.random(first + i, lateral < 0 ? 95 : 96),
          ),
        ],
        // A little into the next piece, so no gap shows between them.
        at(1.04, height - 0.5),
        at(1.04, 0),
      ], true);
    final color = Color.lerp(
      _look.canopyEdge.$1,
      _look.canopyEdge.$2,
      scenery.random(first, 97),
    )!;
    if (_look.drawn) {
      _paintThicket(
        canvas,
        trees,
        first,
        lateral < 0 ? 95 : 96,
        color,
        near.s,
        at,
      );
      return;
    }
    canvas.drawPath(_path, _paint..color = _fog(color, far.s));
  }

  /// A white post with a reflector.
  void _paintPost(Canvas canvas, _Slice p) {
    _box(canvas, p, 0, 0.07, 0, 1, _fog(_look.post, p.s));
    // Reflectors shine back however far they are.
    final mark = _look.night ? _look.postMark : _fog(_look.postMark, p.s);
    _box(canvas, p, 0, 0.07, 0.7, 0.85, mark);
  }

  void _paintRailing(Canvas canvas, _Slice near, _Slice far) {
    final a = _roadHalf(near.at) + 0.7, b = _roadHalf(far.at) + 0.7;
    for (final side in const [-1, 1]) {
      for (final (low, high, color) in [
        (0.0, 0.35, _look.railing.$1),
        (0.85, 1.0, _look.railing.$2),
      ]) {
        _patch(
          canvas,
          near,
          far,
          (side * a, low),
          (side * a, high),
          (side * b, low),
          (side * b, high),
          _fog(color, far.s),
        );
      }
    }
  }

  /// Things grow out of the ground at the far end of the view instead of
  /// popping up: [draw] is scaled around their [foot].
  void _growing(
    Canvas canvas,
    Offset foot,
    double s,
    double view,
    VoidCallback draw,
  ) {
    const over = 60.0;
    final size = (view - s) / over;
    if (size >= 1) return draw();
    if (size <= 0) return;
    canvas
      ..save()
      ..translate(foot.dx, foot.dy)
      ..scale(size)
      ..translate(-foot.dx, -foot.dy);
    draw();
    canvas.restore();
  }

  void _paintPlant(Canvas canvas, Plant o, _Slice p) {
    final base = scenery.surfaceAt(o.at, o.lateral) - _route.elevationAt(o.at);
    painted?.feet.add((p.x, p.z, p.height + base));
    final detailed = p.s < _detailView;
    final foot = Offset(_x(p, 0), _y(p, base));
    _growing(
      canvas,
      foot,
      p.s,
      _objectView,
      () => switch (o.kind) {
        PlantKind.conifer => _conifer(
          canvas,
          p,
          0,
          base,
          o.height,
          detailed: detailed,
        ),
        PlantKind.leafTree => _leafTree(
          canvas,
          p,
          0,
          base,
          o.height,
          detailed: detailed,
        ),
        PlantKind.rock => _rock(canvas, p, 0, base, o.height),
      },
    );
  }

  /// Elevation the floors of a house are measured from, and that of the ground
  /// along its walls. The door is on the side of the road and must not be
  /// buried, so the highest ground there counts.
  (double, List<List<double>>) _groundOf(SceneBuilding b) {
    final feet = scenery.feetOf(b);
    final (north, east) = scenery.plan.forwardAt(b.data.at);
    final side = b.data.lateral < 0 ? -1 : 1;
    var front = 0, best = double.infinity;
    for (var i = 0; i < 4; i++) {
      final (n0, e0) = b.places[i];
      final (n1, e1) = b.places[(i + 1) % 4];
      final (nc, ec) = b.places[(i + 2) % 4];
      // The middle of this wall, seen from the middle of the house.
      final n = (n0 + n1) / 2 - (n0 + nc) / 2;
      final e = (e0 + e1) / 2 - (e0 + ec) / 2;
      final away =
          (e * north - n * east) *
          side /
          math.max(0.1, math.sqrt(n * n + e * e));
      if (away < best) (best, front) = (away, i);
    }
    return (feet[front].reduce(math.max), feet);
  }

  void _paintBuilding(Canvas canvas, SceneBuilding b, double s) {
    if (_look.drawn) return _drawnBuilding(canvas, b, s);
    final d = b.data;
    final (ground, feet) = _groundOf(b);
    final eaves = ground + d.height;
    final seed = (d.at * 3).round() + (d.lateral * 17).round();

    final flat = b.flatRoof;
    // The map gives the height of the ridge, not of the walls.
    final gable = flat ? 0.0 : math.min(d.halfWidth * 0.75, d.height * 0.45);
    final floor = [for (final c in b.places) _seen(c, ground)];
    final top = [for (final c in b.places) _seen(c, eaves - gable)];
    final (light, dark) =
        _look.walls[(b.look * _look.walls.length).floor() % _look.walls.length];

    /// Paints a face if it looks towards the rider.
    bool face(List<_Slice> places, Color color) {
      final corners = _clipped(places);
      if (corners.length < 3) return false;
      var turning = 0.0;
      for (var i = 0, j = corners.length - 1; i < corners.length; j = i++) {
        turning +=
            corners[j].dx * corners[i].dy - corners[i].dx * corners[j].dy;
      }
      if (turning >= 0) return false;
      _path
        ..reset()
        ..addPolygon(corners, true);
      canvas.drawPath(_path, _paint..color = _fog(color, s));
      return true;
    }

    if (flat) {
      face(top, _look.flatRoof);
    } else {
      final roof = b.look * 7 % 1 < 0.7 ? _look.tiledRoof : _look.slateRoof;
      MapPoint half(int i, int j) => (
        (b.places[i].$1 + b.places[j].$1) / 2,
        (b.places[i].$2 + b.places[j].$2) / 2,
      );
      final front = _seen(half(0, 1), eaves), back = _seen(half(2, 3), eaves);
      face([top[1], top[2], back, front], roof.$1);
      face([top[3], top[0], front, back], roof.$2);
      face([top[0], top[1], front], light);
      face([top[2], top[3], back], light);
    }
    for (var i = 0; i < 4; i++) {
      final j = (i + 1) % 4;
      final long = i.isOdd;
      final (n0, e0) = b.places[i];
      final (n1, e1) = b.places[j];
      final parts = feet[i].length - 1;
      final foot = [
        for (final (k, g) in feet[i].indexed)
          _seen((n0 + (n1 - n0) * k / parts, e0 + (e1 - e0) * k / parts), g),
      ];
      painted?.walls.add(_probe(foot));
      if (!face([...foot, top[j], top[i]], long ? dark : light)) {
        continue;
      }
      final wall = [floor[i], floor[j], top[j], top[i]];
      if (s < (_look.night ? _objectView : _detailView) &&
          wall.every((c) => c.z > _near)) {
        _windows(
          canvas,
          [for (final c in wall) Offset(_x(c, 0), _y(c, 0))],
          (long ? d.halfLength : d.halfWidth) * 2,
          d.height - gable,
          s,
          seed + i * 50,
        );
      }
    }
  }

  /// Rows of windows on a wall given by its corners in the picture.
  void _windows(
    Canvas canvas,
    List<Offset> wall,
    double width,
    double height,
    double s,
    int seed,
  ) {
    final floors = (height / 3).floor().clamp(1, 5);
    final columns = (width / 3.4).floor().clamp(1, 8);
    final lit = Path();
    Offset on(double u, double v) => Offset.lerp(
      Offset.lerp(wall[0], wall[1], u),
      Offset.lerp(wall[3], wall[2], u),
      v,
    )!;
    _path.reset();
    for (var f = 0; f < floors; f++) {
      final v0 = (f + 0.4) / floors, v1 = (f + 0.8) / floors;
      for (var c = 0; c < columns; c++) {
        final u0 = (c + 0.32) / columns;
        final u1 = (c + 0.68) / columns;
        final light =
            _look.night && scenery.random(seed + f * 8 + c, 250) < 0.4;
        (light ? lit : _path).addPolygon([
          on(u0, v0),
          on(u1, v0),
          on(u1, v1),
          on(u0, v1),
        ], true);
      }
    }
    canvas.drawPath(_path, _paint..color = _fog(_look.window, s));
    if (_look.night) {
      // Light carries further than what it falls on.
      canvas.drawPath(
        lit,
        _paint..color = _fog(const Color(0xFFFFC765), s * 0.5),
      );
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

  /// Far away, without [detailed], one shape is enough.
  void _conifer(
    Canvas canvas,
    _Slice p,
    double x,
    double base,
    double h, {
    bool detailed = true,
  }) {
    if (_look.drawn) {
      return _poplar(canvas, p, x, base, h, detailed: detailed);
    }
    final w = h * 0.24;
    final (light, dark) = _look.conifer;
    if (!detailed) {
      _shape(canvas, p, x, base, [
        (-w, h * 0.1),
        (0, h),
        (w, h * 0.1),
      ], _look.coniferFar);
      return;
    }
    _box(canvas, p, x, h * 0.03, base, base + h * 0.2, _fog(_look.trunk, p.s));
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

  void _leafTree(
    Canvas canvas,
    _Slice p,
    double x,
    double base,
    double h, {
    bool detailed = true,
  }) {
    if (_look.drawn) {
      return _planeTree(canvas, p, x, base, h, detailed: detailed);
    }
    final w = h * 0.36;
    if (detailed) {
      _box(
        canvas,
        p,
        x,
        h * 0.035,
        base,
        base + h * 0.4,
        _fog(_look.leafTrunk, p.s),
      );
    }
    _shape(canvas, p, x, base, [
      (-w, h * 0.55),
      (-w * 0.6, h * 0.9),
      (w * 0.1, h),
      (w * 0.8, h * 0.85),
      (w, h * 0.5),
      (w * 0.3, h * 0.28),
      (-w * 0.6, h * 0.32),
    ], _look.leaves.$1);
    if (!detailed) return;
    _shape(canvas, p, x, base, [
      (w * 0.1, h),
      (w * 0.8, h * 0.85),
      (w, h * 0.5),
      (w * 0.3, h * 0.28),
    ], _look.leaves.$2);
  }

  void _rock(Canvas canvas, _Slice p, double x, double base, double h) {
    _shape(canvas, p, x, base, [
      (-h, 0.0),
      (-h * 0.6, h * 0.7),
      (h * 0.1, h),
      (h, h * 0.35),
      (h * 1.1, 0.0),
    ], _look.rock.$1);
    _shape(canvas, p, x, base, [
      (h * 0.1, h),
      (h, h * 0.35),
      (h * 1.1, 0.0),
      (h * 0.3, 0.0),
    ], _look.rock.$2);
    _ink(
      canvas,
      [
        for (final (dx, dy) in [
          (-h, 0.0),
          (-h * 0.6, h * 0.7),
          (h * 0.1, h),
          (h, h * 0.35),
          (h * 1.1, 0.0),
        ])
          Offset(_x(p, x + dx), _y(p, base + dy)),
      ],
      p.s,
      p.at.round(),
      close: false,
    );
  }

  void _paintFinish(Canvas canvas, _Slice p) {
    final half = _roadHalf(p.at) + 1;
    for (final x in [-half, half]) {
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
      old.scenery != scenery ||
      old.distance != distance ||
      old.theme != theme ||
      old.camera != camera ||
      old.motion != motion;
}

/// A place as seen by the eyes: [s] metres away, [x] to the right, [z]
/// straight ahead and [height] above eye level. On the road it also knows its
/// place on the route, [at], and which way "one metre to the right of the
/// road" goes, so the ground beside it turns with the road.
class _Slice {
  const _Slice(
    this.s,
    this.at,
    this.x,
    this.z,
    this.height, [
    this.sideX = 1,
    this.sideZ = 0,
  ]);
  final double s;
  final double at;
  final double x;
  final double z;
  final double height;
  final double sideX, sideZ;

  _Slice beside(double lateral, [double up = 0]) {
    final x = this.x + sideX * lateral, z = this.z + sideZ * lateral;
    return _Slice(
      math.sqrt(x * x + z * z),
      at,
      x,
      z,
      height + up,
      sideX,
      sideZ,
    );
  }

  _Slice mix(_Slice to, double t) => _Slice(
    s + (to.s - s) * t,
    at,
    x + (to.x - x) * t,
    z + (to.z - z) * t,
    height + (to.height - height) * t,
  );
}
