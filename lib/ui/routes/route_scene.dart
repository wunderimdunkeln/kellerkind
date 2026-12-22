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
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../player/workout_player.dart' show PlayerState;
import '../../routes/environment/route_environment.dart';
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

  /// Position on the route in metres; the picture follows it.
  final ValueNotifier<double> distance;

  static const _cameraHeight = 2.4;

  /// In third person: how far the camera is behind the rider and above the
  /// road, and where the two are across the road. The rider keeps right, so
  /// the road ahead stays in view.
  static const _behind = 5.2;
  static const _behindHeight = 2.0;

  /// Height of the horizon in the picture, from the top. Higher in third
  /// person, so the tiles at the bottom do not cover the rider's legs.
  static const _level = 0.44, _behindLevel = 0.36;
  static const _behindSide = -0.4;
  static const _riderSide = 0.95;
  static const _roadHalf = 3.0;
  static const _verge = EnvironmentSection.verge;
  static const _view = 900.0;

  /// The first slice, just below the picture.
  static const _nearest = 1.6;
  static const _roadStep = 5.0;
  static const _objectView = 330.0;
  static const _objectEvery = 11.0;
  static const _postEvery = 50.0;

  final Paint _paint = Paint();
  final Path _path = Path();

  // Set per frame.
  double _focal = 0;
  double _centerX = 0;
  double _horizon = 0;

  /// Metres of the eyes to the right of the middle of the road and up, and
  /// their turn to the right in radians.
  double _eyeSide = 0;
  double _eyeHeight = _cameraHeight;
  double _eyeTurn = 0;

  /// One pixel of a picture 1080 pixels high, for line widths.
  double _unit = 1;

  /// The middle of the road ahead: metres to the right and straight ahead,
  /// from [_roadFrom] on and then at every multiple of [_roadStep].
  final Float64List _roadX = Float64List(_view ~/ _roadStep + 10);
  final Float64List _roadZ = Float64List(_view ~/ _roadStep + 10);
  double _roadFrom = 0;

  /// Elevation of the eyes.
  double _eyeLevel = 0;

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
    _eyeSide = third ? _behindSide : (m?.eyeSide ?? 0);
    _eyeHeight = third ? _behindHeight : _cameraHeight + (m?.eyeUp ?? 0);
    _eyeTurn = third ? 0 : (m?.eyeTurn ?? 0);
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
    _followRoad(d);
    final slices = _slices(d);
    // Far to near, so hills hide what lies behind them.
    final lines = _linesBySlice(slices, size);
    final objects = _objectsBySlice(slices);
    for (var i = slices.length - 1; i > 0; i--) {
      final near = slices[i - 1], far = slices[i];
      final section = scenery.sectionAt((near.at + far.at) / 2);
      section == null
          ? _paintInvented(canvas, near, far, slices)
          : _paintReal(
              canvas,
              section,
              i > 1 ? slices[i - 2] : null,
              near,
              far,
              lines: lines[i - 1],
              objects: objects[i - 1],
              slices: slices,
            );
    }
    if (_look.night) _paintHeadlight(canvas, size, slices);
    if (third) _paintRider(canvas, slices);
    if (_look.drawn) {
      // The dark corners belong to the picture and do not tilt with it.
      canvas.restore();
      _paintVignette(canvas, picture);
    }
    canvas.restore();
  }

  void _paintRider(Canvas canvas, List<_Slice> slices) {
    final at = distance.value;
    final p = _pointAt(at);
    RiderPainter(
      canvas,
      RiderView(
        focal: _focal,
        center: Offset(_centerX, _horizon),
        x: p.x + _riderSide,
        height: p.height,
        z: p.z,
        turn: scenery.headingAt(at) - scenery.headingAt(at - _behind),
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
    final heading = scenery.headingAt(d) + _eyeTurn;
    if (_look.night) _paintNightSky(canvas, size, heading);
    if (scenery.sectionAt(d) != null) {
      _skyline(canvas, size, d, heading, _look.ridgeFar, far: true);
      _skyline(canvas, size, d, heading, _look.hillsNear, far: false);
      return;
    }
    _ridge(canvas, size, heading, 40, 0.13, 0.9, _look.ridgeFar);
    _ridge(canvas, size, heading, 41, 0.065, 1.7, _look.ridgeNear);
    canvas.drawRect(
      Rect.fromLTRB(0, _horizon - 1, size.width, size.height),
      _paint..color = _fog(_look.ground, _view),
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
    final half = math.atan(size.width / 2 / _focal) * 1.25 + step;
    final first = ((heading - half) / step).floor();
    final last = ((heading + half) / step).ceil();
    final ground = Path()..moveTo(-1, size.height);
    _path
      ..reset()
      ..moveTo(-1, size.height);
    for (var i = first; i <= last; i++) {
      final x = _centerX + _focal * (i * step - heading);
      var rise = scenery.skylineAt(d, i * step, far: far);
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
    canvas.drawPath(ground, _paint..color = _fog(_look.ground, _view));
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
      final x = _centerX + _focal * (i * step - heading);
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

  /// Follows the middle of the road ahead in short steps between fixed places
  /// on the route. Everything in the picture stands on this line, so it
  /// glides past: measured from slice to slice it would jump whenever the
  /// slices change.
  void _followRoad(double d) {
    _roadFrom = d + _nearest;
    _eyeLevel = _route.elevationAt(d) + _eyeHeight;
    // Turning the eyes to the right moves the road to the left.
    final cos = math.cos(_eyeTurn), sin = math.sin(_eyeTurn);
    var x = -_eyeSide * cos - _nearest * sin, z = _nearest * cos;
    final heading = scenery.headingAt(d) + _eyeTurn;
    var at = _roadFrom, angle = -_eyeTurn;
    _roadX[0] = x;
    _roadZ[0] = z;
    final first = (at / _roadStep).floor() + 1;
    for (var i = 1; i < _roadX.length; i++) {
      final next = (first + i - 1) * _roadStep;
      final to = _seenTurn(scenery.headingAt(next) - heading);
      final along = (angle + to) / 2, ds = next - at;
      x += math.sin(along) * ds;
      z += math.cos(along) * ds;
      _roadX[i] = x;
      _roadZ[i] = z;
      angle = to;
      at = next;
    }
  }

  /// Hairpins would lead the road back towards the rider, which the picture
  /// cannot show: beyond a wide bend the road only turns away a little more.
  static double _seenTurn(double angle) {
    const free = 0.7, more = 0.45;
    final over = angle.abs() - free;
    if (over <= 0) return angle;
    final e = math.exp(-2 * over / more);
    return angle.sign * (free + more * (1 - e) / (1 + e));
  }

  /// The camera view of the middle of the road at a place on the route, from
  /// the first slice on.
  _Slice _pointAt(double at) {
    final first = (_roadFrom / _roadStep).floor();
    final n = math.max(0, (at / _roadStep).floor() - first);
    final i = math.min(n, _roadX.length - 2);
    final from = i == 0 ? _roadFrom : (first + i) * _roadStep;
    final f = (at - from) / ((first + i + 1) * _roadStep - from);
    return _Slice(
      at - _roadFrom + _nearest,
      at,
      _roadX[i] + (_roadX[i + 1] - _roadX[i]) * f,
      _roadZ[i] + (_roadZ[i + 1] - _roadZ[i]) * f,
      _route.elevationAt(at) - _eyeLevel,
    );
  }

  /// Cross sections of the road from near to far. They sit at fixed places
  /// on the route, close together near the rider.
  List<_Slice> _slices(double d) {
    final out = <_Slice>[];
    var s = _nearest;
    while (s < _view) {
      out.add(_pointAt(d + s));
      final spacing = s < 120 ? 5.0 : (s < 480 ? 15.0 : 30.0);
      var next = (((d + s) / spacing).floor() + 1) * spacing - d;
      if (next - s < 0.5) next += spacing;
      s = next;
    }
    return out;
  }

  /// Where the ground [lateral] metres beside the road is in the picture
  /// painted last.
  @visibleForTesting
  Offset placeOf(double at, double lateral) {
    final p = _pointAt(at);
    return Offset(_x(p, lateral), _y(p, 0));
  }

  double _x(_Slice s, double lateral) =>
      _centerX + _focal * (s.x + lateral) / s.z;
  double _y(_Slice s, double height) =>
      _horizon - _focal * (s.height + height) / s.z;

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

  /// Colours alternate every 30 m, which makes the speed visible.
  static bool _alternate(_Slice near, _Slice far) =>
      ((near.at + far.at) / 2 / 30).floor().isEven;

  void _paintInvented(
    Canvas canvas,
    _Slice near,
    _Slice far,
    List<_Slice> slices,
  ) {
    final mid = (near.at + far.at) / 2;
    final alt = _alternate(near, far);
    for (final side in const [-1, 1]) {
      final reachNear = _reach(near, side), reachFar = _reach(far, side);
      final land = scenery.inventedLandAt(mid, side);
      final ground = _fog(_groundColor(land, alt), far.s);
      _quad(
        canvas,
        near,
        far,
        side * _verge,
        side * reachNear,
        ground,
        farTo: side * reachFar,
        nearRise: scenery.inventedRise(near.at, side, reachNear),
        farRise: scenery.inventedRise(far.at, side, reachFar),
      );
      _quad(
        canvas,
        near,
        far,
        0,
        side * _verge,
        _fog(_groundColor(InventedLand.meadow, !alt), far.s),
      );
    }
    _paintRoad(canvas, near, far, slices);
    if (near.s < _objectView) {
      _paintObjects(canvas, near, far);
      _paintRoadside(
        canvas,
        near,
        far,
        slices,
        (side) => scenery.inventedLandAt(mid, side) == InventedLand.village,
      );
    }
  }

  void _paintRoad(Canvas canvas, _Slice near, _Slice far, List<_Slice> slices) {
    if (_look.drawn) {
      _paintBrokenRoad(canvas, near, far, slices);
      final end = _route.lengthM;
      if (near.at < end && far.at >= end) _paintFinish(canvas, near, far, end);
      return;
    }
    final alt = _alternate(near, far);
    final mid = (near.at + far.at) / 2;
    final end = _route.lengthM;
    _quad(
      canvas,
      near,
      far,
      -_roadHalf,
      _roadHalf,
      _fog(alt ? _look.road : _look.roadAlt, far.s),
    );
    if (far.s < 300) {
      final line = _fog(_look.line, far.s);
      _quad(canvas, near, far, -_roadHalf + 0.2, -_roadHalf + 0.35, line);
      _quad(canvas, near, far, _roadHalf - 0.35, _roadHalf - 0.2, line);
      if ((mid / 5).floor() % 3 == 0) {
        _quad(canvas, near, far, -0.08, 0.08, line);
      }
    }
    if (near.at < end && far.at >= end) _paintFinish(canvas, near, far, end);
  }

  void _paintObjects(Canvas canvas, _Slice near, _Slice far) {
    for (
      var n = (far.at / _objectEvery).ceil() - 1;
      n * _objectEvery >= near.at;
      n--
    ) {
      final p = _pointAt(n * _objectEvery);
      if (p.s < 3 || p.s > _objectView) continue;
      for (final side in const [-1, 1]) {
        _paintObject(canvas, p, n, side);
      }
    }
  }

  /// Posts, lamps or telegraph poles; [town] tells on which side people live.
  void _paintRoadside(
    Canvas canvas,
    _Slice near,
    _Slice far,
    List<_Slice> slices,
    bool Function(int side) town,
  ) {
    if (_look.drawn) {
      _paintTufts(canvas, near, far);
      return _paintPoles(canvas, near, far, slices);
    }
    _paintPosts(canvas, near, far);
    if (_look.night) _paintLamps(canvas, near, far, town);
  }

  void _paintPosts(Canvas canvas, _Slice near, _Slice far) {
    for (
      var n = (far.at / _postEvery).ceil() - 1;
      n * _postEvery >= near.at;
      n--
    ) {
      final p = _pointAt(n * _postEvery);
      if (p.s < 4 || p.s > 200) continue;
      for (final side in const [-1, 1]) {
        final lateral = side * (_roadHalf + 0.8);
        _box(canvas, p, lateral, 0.07, 0, 1, _fog(_look.post, p.s));
        _box(
          canvas,
          p,
          lateral,
          0.07,
          0.7,
          0.85,
          // Reflectors shine back however far they are.
          _look.night ? _look.postMark : _fog(_look.postMark, p.s),
        );
      }
    }
  }

  void _paintObject(Canvas canvas, _Slice p, int n, int side) {
    final land = scenery.inventedLandAt(p.at, side);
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
    final lateral = side * (_verge + 2.5 + place * spread);
    final rise = scenery.inventedRise(p.at, side, lateral.abs());
    final foot = Offset(_x(p, lateral), _y(p, rise));
    _growing(canvas, foot, p.s, _objectView, () {
      if (land == InventedLand.village && size > 0.35) {
        _house(canvas, p, lateral + side * 5, rise, n, size);
      } else if (land == InventedLand.alpine) {
        _rock(canvas, p, lateral, rise, 0.8 + size * 2);
      } else if (land == InventedLand.forest ? place < 0.7 : size > 0.7) {
        _conifer(canvas, p, lateral, rise, 7 + size * 7);
      } else {
        _leafTree(canvas, p, lateral, rise, 5 + size * 4);
      }
    });
  }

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
  ) {
    _path
      ..reset()
      ..moveTo(_x(far, farIn.$1), _y(far, farIn.$2))
      ..lineTo(_x(far, farOut.$1), _y(far, farOut.$2))
      ..lineTo(_x(near, nearOut.$1), _y(near, nearOut.$2) + 1.5)
      ..lineTo(_x(near, nearIn.$1), _y(near, nearIn.$2) + 1.5)
      ..close();
    canvas.drawPath(_path, _paint..color = color);
  }

  void _paintReal(
    Canvas canvas,
    SceneSection section,
    _Slice? nearer,
    _Slice near,
    _Slice far, {
    required List<_Quad>? lines,
    required List<Object>? objects,
    required List<_Slice> slices,
  }) {
    const strips = EnvironmentSection.strips;
    final alt = _alternate(near, far);
    final mid = (near.at + far.at) / 2;
    for (final side in const [-1, 1]) {
      final reach = math.max(_reach(near, side), _reach(far, side));
      // From outside to inside, so a bank hides the low land behind it.
      for (var k = strips.length - 1; k >= 0; k--) {
        final inner = k == 0 ? _verge : strips[k - 1];
        if (inner > reach) continue;
        final outer = k == strips.length - 1
            ? math.max(reach, strips[k])
            : strips[k];
        final land = scenery.landAt(section, mid, side, k);
        final canopy = _isCanopy(land, k);
        final up = canopy ? RouteScenery.canopyHeight : 0.0;
        double rise(_Slice s, int strip) =>
            strip < 0 ? 0 : scenery.riseAt(s.at, side, strip);
        final nearIn = rise(near, k - 1), nearOut = rise(near, k);
        final farIn = rise(far, k - 1), farOut = rise(far, k);
        _patch(
          canvas,
          near,
          far,
          (side * inner, nearIn + up),
          (side * outer, nearOut + up),
          (side * inner, farIn + up),
          (side * outer, farOut + up),
          _fog(
            canopy
                ? (alt ? _look.canopy.$1 : _look.canopy.$2)
                : _slopeColor(land, alt, (nearOut - nearIn) / (outer - inner)),
            far.s,
          ),
        );
        if (_look.drawn && !canopy && near.s < 160) {
          _inkSlope(
            canvas,
            near,
            far,
            (side * inner, nearIn, farIn),
            (side * outer, nearOut, farOut),
          );
        }
        if (!canopy) continue;
        final edge = _fog(_look.canopyEdge.$1, far.s);
        // The edge of the forest along the road …
        if (!_isCanopy(scenery.landAt(section, mid, side, k - 1), k - 1)) {
          _forestEdge(canvas, near, far, side * inner, nearIn, farIn);
        }
        // … and where it begins ahead.
        final before = nearer == null
            ? null
            : scenery.sectionAt((nearer.at + near.at) / 2);
        if (before != null &&
            !_isCanopy(
              scenery.landAt(before, (nearer!.at + near.at) / 2, side, k),
              k,
            )) {
          _patch(
            canvas,
            near,
            near,
            (side * inner, nearIn),
            (side * outer, nearOut),
            (side * inner, nearIn + up),
            (side * outer, nearOut + up),
            edge,
          );
        }
      }
    }
    final bridge = scenery.overWater(section, mid);
    for (final side in const [-1, 1]) {
      _quad(
        canvas,
        near,
        far,
        0,
        side * _verge,
        _fog(_landColor(bridge ? Land.water : Land.meadow, !alt), far.s),
      );
    }
    if (lines != null) {
      for (final q in lines) {
        _path
          ..reset()
          ..addPolygon(q.corners, true);
        canvas.drawPath(_path, _paint..color = q.color);
      }
    }
    _paintRoad(canvas, near, far, slices);
    if (bridge) _paintRailing(canvas, near, far);
    if (objects != null) {
      for (final o in objects.reversed) {
        o is Plant
            ? _paintPlant(canvas, o)
            : _growing(
                canvas,
                _place(slices, (o as SceneBuilding).from, o.data.lateral),
                o.from - slices.first.at,
                _buildingView,
                () => _paintBuilding(canvas, o, slices),
              );
      }
    }
    if (near.s < _objectView && !bridge) {
      _paintRoadside(
        canvas,
        near,
        far,
        slices,
        (side) => scenery.landAt(section, mid, side, 0) == Land.settlement,
      );
    }
  }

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
      final p = _pointAt(near.at + (far.at - near.at) * f);
      return Offset(
        _x(p, lateral),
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

  void _paintRailing(Canvas canvas, _Slice near, _Slice far) {
    const x = _roadHalf + 0.7;
    for (final side in const [-x, x]) {
      for (final (low, high, color) in [
        (0.0, 0.35, _look.railing.$1),
        (0.85, 1.0, _look.railing.$2),
      ]) {
        _patch(
          canvas,
          near,
          far,
          (side, low),
          (side, high),
          (side, low),
          (side, high),
          _fog(color, far.s),
        );
      }
    }
  }

  /// Index of the slice right before [at].
  static int _sliceAt(List<_Slice> slices, double at) {
    var low = 0, high = slices.length - 2;
    while (low < high) {
      final mid = (low + high + 1) >> 1;
      slices[mid].at <= at ? low = mid : high = mid - 1;
    }
    return low;
  }

  /// Where a point [height] metres above the ground is in the picture. What
  /// lies behind the rider is moved to the edge of the view.
  Offset _place(
    List<_Slice> slices,
    double at,
    double lateral, [
    double height = 0,
  ]) {
    final a = at.clamp(slices.first.at, slices.last.at);
    final p = _pointAt(a);
    return Offset(_x(p, lateral), _y(p, scenery.groundAt(a, lateral) + height));
  }

  /// Roads, railways and rivers in view, by the slice they are drawn with:
  /// the nearest they touch, so its ground does not cover them.
  Map<int, List<_Quad>> _linesBySlice(List<_Slice> slices, Size size) {
    final out = <int, List<_Quad>>{};
    final from = slices.first.at;
    final to = math.min(from + _lineView, slices.last.at);
    for (final section in scenery.sectionsBetween(from, to)) {
      for (final l in section.lines) {
        if (l.to < from || l.from > to) continue;
        for (var i = 0; i < l.at.length - 1; i++) {
          _addPieces(out, slices, l, i, from, to, size);
        }
      }
    }
    return out;
  }

  /// Direction across line [l] at its point [i], as long as half its width.
  static (double, double) _across(EnvironmentLine l, int i) {
    final a = math.max(0, i - 1), b = math.min(l.at.length - 1, i + 1);
    final ds = l.at[b] - l.at[a], dl = l.lateral[b] - l.lateral[a];
    final length = math.sqrt(ds * ds + dl * dl);
    if (length < 0.01) return (0, l.kind.halfWidth);
    return (-dl / length * l.kind.halfWidth, ds / length * l.kind.halfWidth);
  }

  void _addPieces(
    Map<int, List<_Quad>> out,
    List<_Slice> slices,
    EnvironmentLine l,
    int i,
    double from,
    double to,
    Size size,
  ) {
    final a0 = l.at[i], a1 = l.at[i + 1];
    if (math.max(a0, a1) < from || math.min(a0, a1) > to) return;
    final l0 = l.lateral[i], l1 = l.lateral[i + 1];
    final (as0, al0) = _across(l, i);
    final (as1, al1) = _across(l, i + 1);
    // Short pieces close by, so lines follow the ground and the bends.
    final piece = math.min(a0, a1) - from < 100 ? 8.0 : 20.0;
    final steps = math.max(
      1,
      (math.max((a1 - a0).abs(), (l1 - l0).abs()) / piece).ceil(),
    );
    final cuts = [for (var k = 0; k <= steps; k++) k / steps];
    // Only roads join the ridden one; the others go under it.
    if (!l.kind.paved && l0 != l1) {
      for (final edge in const [-_roadHalf, _roadHalf]) {
        final t = (edge - l0) / (l1 - l0);
        if (t > 0 && t < 1) cuts.add(t);
      }
      cuts.sort();
    }
    for (var k = 0; k < cuts.length - 1; k++) {
      final t0 = cuts[k], t1 = cuts[k + 1];
      double mix(double p, double q, double t) => p + (q - p) * t;
      final s0 = mix(a0, a1, t0), s1 = mix(a0, a1, t1);
      final x0 = mix(l0, l1, t0), x1 = mix(l0, l1, t1);
      if (!l.kind.paved && ((x0 + x1) / 2).abs() < _roadHalf) continue;
      final ds0 = mix(as0, as1, t0), dl0 = mix(al0, al1, t0);
      final ds1 = mix(as0, as1, t1), dl1 = mix(al0, al1, t1);
      final nearest = math.min(
        math.min(s0 - ds0, s0 + ds0),
        math.min(s1 - ds1, s1 + ds1),
      );
      final furthest = math.max(
        math.max(s0 - ds0, s0 + ds0),
        math.max(s1 - ds1, s1 + ds1),
      );
      if (furthest < from || nearest > to) continue;
      final corners = [
        _place(slices, s0 - ds0, x0 - dl0),
        _place(slices, s1 - ds1, x1 - dl1),
        _place(slices, s1 + ds1, x1 + dl1),
        _place(slices, s0 + ds0, x0 + dl0),
      ];
      if (corners.every((c) => c.dx < 0) ||
          corners.every((c) => c.dx > size.width)) {
        continue;
      }
      (out[_sliceAt(slices, math.max(nearest, from))] ??= []).add(
        _Quad(corners, _fog(_look.lines[l.kind]!, nearest - from)),
      );
    }
  }

  /// Trees and buildings in view by slice, near to far.
  Map<int, List<Object>> _objectsBySlice(List<_Slice> slices) {
    final out = <int, List<Object>>{};
    final from = slices.first.at;
    // Long buildings can begin behind the rider.
    for (final section in scenery.sectionsBetween(from - 60, from + 460)) {
      for (final o in section.objects) {
        final double at;
        if (o is Plant) {
          at = o.at;
          if (at < from + 3 || at > from + _objectView) continue;
        } else {
          final b = o as SceneBuilding;
          if (2 * b.data.at - b.from < from + 1) continue;
          if (b.from > from + _buildingView) continue;
          at = math.max(b.from, from);
        }
        (out[_sliceAt(slices, at)] ??= []).add(o);
      }
    }
    return out;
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

  void _paintPlant(Canvas canvas, Plant o) {
    final p = _pointAt(o.at);
    final base = scenery.groundAt(o.at, o.lateral);
    final detailed = p.s < _detailView;
    final foot = Offset(_x(p, o.lateral), _y(p, base));
    _growing(
      canvas,
      foot,
      p.s,
      _objectView,
      () => switch (o.kind) {
        PlantKind.conifer => _conifer(
          canvas,
          p,
          o.lateral,
          base,
          o.height,
          detailed: detailed,
        ),
        PlantKind.leafTree => _leafTree(
          canvas,
          p,
          o.lateral,
          base,
          o.height,
          detailed: detailed,
        ),
        PlantKind.rock => _rock(canvas, p, o.lateral, base, o.height),
      },
    );
  }

  void _paintBuilding(Canvas canvas, SceneBuilding b, List<_Slice> slices) {
    final d = b.data;
    final s = math.max(0.0, b.from - slices.first.at);
    // On a slope the walls reach down to the lowest corner.
    final heights = [for (final c in b.corners) scenery.groundAt(c.$1, c.$2)];
    final low = heights.reduce(math.min) - 0.5;
    final ground = heights.reduce((a, h) => a + h) / 4;
    final drawn = _look.drawn;
    // Drawn houses are narrow, much too tall and lean away from the road.
    final wallHeight = d.height * (drawn ? 1.8 + b.look * 1.4 : 1);
    final lean = drawn
        ? (b.look * 13 % 1) * 0.09 * (d.lateral < 0 ? -1 : 1)
        : 0.0;
    final eaves = ground + wallHeight;
    final seed = (d.at * 3).round() + (d.lateral * 17).round();
    Offset at((double, double) c, double height) {
      final a = c.$1.clamp(slices.first.at, slices.last.at);
      final p = _pointAt(a);
      return Offset(
        _x(p, c.$2 + lean * math.max(0, height - ground)),
        _y(p, height),
      );
    }

    final bottom = [for (final c in b.corners) at(c, low)];
    final flat = b.flatRoof;
    // The map gives the height of the ridge, not of the walls.
    final gable = flat
        ? 0.0
        : drawn
        ? math.min(d.halfWidth * 1.5, wallHeight * 0.4)
        : math.min(d.halfWidth * 0.75, d.height * 0.45);
    final top = [for (final c in b.corners) at(c, eaves - gable)];
    final (light, dark) =
        _look.walls[(b.look * _look.walls.length).floor() % _look.walls.length];

    /// Paints a face if it looks towards the rider.
    bool face(List<Offset> corners, Color color) {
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
      _ink(canvas, corners, s, seed);
      return true;
    }

    if (flat) {
      face(top, _look.flatRoof);
    } else {
      final roof = b.look * 7 % 1 < 0.7 ? _look.tiledRoof : _look.slateRoof;
      (double, double) half(int i, int j) => (
        (b.corners[i].$1 + b.corners[j].$1) / 2,
        (b.corners[i].$2 + b.corners[j].$2) / 2,
      );
      final front = at(half(0, 1), eaves), back = at(half(2, 3), eaves);
      if (drawn && s < _detailView) {
        // A chimney on the ridge, its foot hidden by the roof.
        final foot = Offset.lerp(front, back, 0.3)!;
        final size = (bottom[0] - top[0]).distance / (wallHeight + 0.5 - gable);
        final chimney = Rect.fromLTRB(
          foot.dx - 0.4 * size,
          foot.dy - 1.8 * size,
          foot.dx + 0.4 * size,
          foot.dy + size,
        );
        canvas.drawRect(chimney, _paint..color = _fog(roof.$2, s));
        _ink(
          canvas,
          [
            chimney.bottomLeft,
            chimney.topLeft,
            chimney.topRight,
            chimney.bottomRight,
          ],
          s,
          seed + 9,
          close: false,
        );
      }
      face([top[1], top[2], back, front], roof.$1);
      face([top[3], top[0], front, back], roof.$2);
      face([top[0], top[1], front], light);
      face([top[2], top[3], back], light);
    }
    for (var i = 0; i < 4; i++) {
      final j = (i + 1) % 4;
      final long = i.isOdd;
      if (!face([bottom[i], bottom[j], top[j], top[i]], long ? dark : light)) {
        continue;
      }
      if (s < (_look.night ? _objectView : _detailView)) {
        _windows(
          canvas,
          [bottom[i], bottom[j], top[j], top[i]],
          (long ? d.halfLength : d.halfWidth) * 2,
          wallHeight - gable,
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
    final drawn = _look.drawn;
    final floors = (height / 3).floor().clamp(1, drawn ? 9 : 5);
    final columns = (width / (drawn ? 2.7 : 3.4)).floor().clamp(1, 8);
    final slim = drawn ? 0.05 : 0.0;
    final lit = Path();
    Offset on(double u, double v) => Offset.lerp(
      Offset.lerp(wall[0], wall[1], u),
      Offset.lerp(wall[3], wall[2], u),
      v,
    )!;
    _path.reset();
    for (var f = 0; f < floors; f++) {
      final v0 = (f + 0.4 - 3 * slim) / floors, v1 = (f + 0.8) / floors;
      for (var c = 0; c < columns; c++) {
        final u0 = (c + 0.32 + slim) / columns;
        final u1 = (c + 0.68 - slim) / columns;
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
    if (drawn) _paintFacade(canvas, on, floors, columns, s, seed);
    if (_look.night) {
      // Light carries further than what it falls on.
      canvas.drawPath(
        lit,
        _paint..color = _fog(const Color(0xFFFFC765), s * 0.5),
      );
    }
    if (drawn && s < 70) {
      for (var f = 1; f < floors; f++) {
        _ink(
          canvas,
          [on(0, f / floors), on(1, f / floors)],
          s,
          seed + 30 + f,
          close: false,
          width: 0.5,
        );
      }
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
    _box(
      canvas,
      p,
      x,
      h * 0.03,
      base - 0.5,
      base + h * 0.2,
      _fog(_look.trunk, p.s),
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
        base - 0.5,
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
      (-h, -0.3),
      (-h * 0.6, h * 0.7),
      (h * 0.1, h),
      (h, h * 0.35),
      (h * 1.1, -0.3),
    ], _look.rock.$1);
    _shape(canvas, p, x, base, [
      (h * 0.1, h),
      (h, h * 0.35),
      (h * 1.1, -0.3),
      (h * 0.3, -0.3),
    ], _look.rock.$2);
    _ink(
      canvas,
      [
        for (final (dx, dy) in [
          (-h, -0.3),
          (-h * 0.6, h * 0.7),
          (h * 0.1, h),
          (h, h * 0.35),
          (h * 1.1, -0.3),
        ])
          Offset(_x(p, x + dx), _y(p, base + dy)),
      ],
      p.s,
      p.at.round(),
      close: false,
    );
  }

  void _house(
    Canvas canvas,
    _Slice p,
    double x,
    double base,
    int n,
    double size,
  ) {
    final drawn = _look.drawn, night = _look.night;
    final w = (3.5 + size * 2) * (drawn ? 0.75 : 1);
    final h = (4 + size * 2) * (drawn ? 2.1 : 1);
    final ridge = drawn ? 1.35 : 1.55;
    final roof = scenery.random(n, 80) < 0.7
        ? _look.tiledRoof.$1
        : _look.slateRoof.$1;
    _shape(canvas, p, x, base, [
      (-w, -1.5),
      (-w, h),
      (w, h),
      (w, -1.5),
    ], _look.walls.first.$1);
    _shape(canvas, p, x, base, [
      (-w * 1.12, h),
      (-w * 0.55, h * ridge),
      (w * 0.55, h * ridge),
      (w * 1.12, h),
    ], roof);
    for (final dx in [-w * 0.5, w * 0.5]) {
      final lit = night && scenery.random(n, dx < 0 ? 251 : 252) < 0.6;
      for (final (low, high) in [
        if (drawn) ...[(0.12, 0.28), (0.7, 0.86)],
        (0.4, drawn ? 0.56 : 0.7),
      ]) {
        _shape(canvas, p, x + dx, base, [
          (-0.6, h * low),
          (-0.6, h * high),
          (0.6, h * high),
          (0.6, h * low),
        ], lit ? const Color(0xFFFFC765) : _look.window);
      }
    }
    if (!drawn) return;
    Offset at(double dx, double dy) => Offset(_x(p, x + dx), _y(p, base + dy));
    _ink(
      canvas,
      [at(-w, -1.5), at(-w, h), at(w, h), at(w, -1.5)],
      p.s,
      n * 9,
      close: false,
    );
    _ink(
      canvas,
      [
        at(-w * 1.12, h),
        at(-w * 0.55, h * ridge),
        at(w * 0.55, h * ridge),
        at(w * 1.12, h),
      ],
      p.s,
      n * 9 + 4,
    );
  }

  void _paintFinish(Canvas canvas, _Slice near, _Slice far, double end) {
    final p = _pointAt(end);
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
      old.scenery != scenery ||
      old.distance != distance ||
      old.theme != theme ||
      old.camera != camera ||
      old.motion != motion;
}

/// A piece of a road or river in the picture.
class _Quad {
  const _Quad(this.corners, this.color);
  final List<Offset> corners;
  final Color color;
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
