/// The looks a route can be drawn in.
///
/// A theme only changes how things are drawn, never what stands where: that
/// is decided by `RouteScenery` from the map data, so changing the theme needs
/// no new download.
library;

import 'package:material_ui/material_ui.dart';

import '../../routes/environment/route_environment.dart' show Land, LineKind;

/// The themes the rider can choose from before a ride.
enum RouteTheme {
  /// Light, flat shapes with sharp corners, like the rest of the app.
  clear('Klar', 'Hell, flach und kantig', SceneLook._clear),

  /// Inspired by the drawn world of "Les Triplettes de Belleville": sepia and
  /// olive, loose ink lines, buildings much too tall, crooked plane trees and
  /// telegraph poles. No figures or places from the film.
  belleville(
    'Belleville',
    'Tusche und Sepia, schiefe hohe Häuser, Platanen am Straßenrand',
    SceneLook._belleville,
  ),

  /// Alone in the dark: moon, stars, lit windows and the bike's headlight.
  night(
    'Nachtfahrt',
    'Mond und Sterne, erleuchtete Fenster, dein Scheinwerfer voraus',
    SceneLook._night,
  );

  const RouteTheme(this.label, this.description, this.look);

  final String label;
  final String description;
  final SceneLook look;

  /// The saved name of a theme; anything unknown is null.
  static RouteTheme? byName(Object? name) {
    for (final t in values) {
      if (t.name == name) return t;
    }
    return null;
  }
}

/// Colours and drawing style of a [RouteTheme]. Pairs of land colours
/// alternate along the road, which makes the speed visible; other pairs are
/// the lit and the shaded side.
class SceneLook {
  const SceneLook._({
    required this.sky,
    required this.haze,
    required this.ridgeFar,
    required this.ridgeNear,
    required this.hillsNear,
    required this.ground,
    required this.road,
    required this.roadAlt,
    required this.line,
    required this.post,
    required this.postMark,
    required this.land,
    required this.village,
    required this.canopy,
    required this.canopyEdge,
    required this.lines,
    required this.walls,
    required this.tiledRoof,
    required this.slateRoof,
    required this.flatRoof,
    required this.window,
    required this.railing,
    required this.conifer,
    required this.coniferFar,
    required this.leaves,
    required this.trunk,
    required this.leafTrunk,
    required this.rock,
    this.ink,
    this.night = false,
  });

  final Color sky;

  /// The sky at the horizon; distant things fade into it.
  final Color haze;
  final Color ridgeFar;
  final Color ridgeNear;
  final Color hillsNear;
  final Color ground;
  final Color road;
  final Color roadAlt;

  /// Markings on the road.
  final Color line;
  final Color post;
  final Color postMark;
  final Map<Land, (Color, Color)> land;
  final (Color, Color) village;
  final (Color, Color) canopy;
  final (Color, Color) canopyEdge;
  final Map<LineKind, Color> lines;
  final List<(Color, Color)> walls;
  final (Color, Color) tiledRoof;
  final (Color, Color) slateRoof;
  final Color flatRoof;
  final Color window;
  final (Color, Color) railing;
  final (Color, Color) conifer;
  final Color coniferFar;
  final (Color, Color) leaves;
  final Color trunk;
  final Color leafTrunk;
  final (Color, Color) rock;

  /// With ink the scene is a drawing: outlines, tall crooked houses, round
  /// treetops, clouds and telegraph poles.
  final Color? ink;

  /// Moon, stars, street lamps, lit windows and the headlight.
  final bool night;

  bool get drawn => ink != null;

  static const _clear = SceneLook._(
    sky: Color(0xFFC9DFEE),
    haze: Color(0xFFEFF3F2),
    ridgeFar: Color(0xFFCBD8DF),
    ridgeNear: Color(0xFFB4C8C4),
    hillsNear: Color(0xFFB7CBB4),
    ground: Color(0xFFC9DBB2),
    road: Color(0xFF8A8F96),
    roadAlt: Color(0xFF858A91),
    line: Color(0xFFFFFFFF),
    post: Color(0xFFFFFFFF),
    postMark: Color(0xFF15171A),
    land: {
      Land.meadow: (Color(0xFFBFD6A0), Color(0xFFC6DBA9)),
      Land.field: (Color(0xFFE6D9A2), Color(0xFFECE0AE)),
      Land.forest: (Color(0xFFA5C096), Color(0xFFABC59C)),
      Land.settlement: (Color(0xFFCFDCBC), Color(0xFFD5E1C4)),
      Land.industrial: (Color(0xFFD3D3CC), Color(0xFFD9D9D3)),
      Land.water: (Color(0xFF8DB9D3), Color(0xFF92BDD6)),
      Land.rock: (Color(0xFFCFCFC2), Color(0xFFD6D6CA)),
      Land.ice: (Color(0xFFEDF3F6), Color(0xFFF3F7F9)),
      Land.sand: (Color(0xFFE9DDBB), Color(0xFFEEE3C5)),
      Land.wetland: (Color(0xFFB3CBA6), Color(0xFFBAD0AE)),
    },
    village: (Color(0xFFCADBB3), Color(0xFFD0DFBB)),
    canopy: (Color(0xFF7FA878), Color(0xFF86AE7E)),
    canopyEdge: (Color(0xFF66905F), Color(0xFF5A8455)),
    lines: {
      LineKind.highway: Color(0xFF8A8F96),
      LineKind.mainRoad: Color(0xFF8A8F96),
      LineKind.road: Color(0xFF999DA2),
      LineKind.lane: Color(0xFF999DA2),
      LineKind.track: Color(0xFFCDBC9A),
      LineKind.path: Color(0xFFD9CDB1),
      LineKind.rail: Color(0xFFA0978B),
      LineKind.river: Color(0xFF8DB9D3),
      LineKind.stream: Color(0xFF8DB9D3),
    },
    walls: [
      (Color(0xFFF4F0E8), Color(0xFFE3DED3)),
      (Color(0xFFF1E6D2), Color(0xFFE0D3BB)),
      (Color(0xFFE9E4DF), Color(0xFFD8D2CB)),
      (Color(0xFFF0DDD0), Color(0xFFDFCABB)),
    ],
    tiledRoof: (Color(0xFFC07F67), Color(0xFFAF705A)),
    slateRoof: (Color(0xFF858B93), Color(0xFF747A82)),
    flatRoof: Color(0xFFB9BCBD),
    window: Color(0xFF8FA3AE),
    railing: (Color(0xFFC4C2BA), Color(0xFF8C9298)),
    conifer: (Color(0xFF5F8F67), Color(0xFF4C7A56)),
    coniferFar: Color(0xFF568660),
    leaves: (Color(0xFF8DB36B), Color(0xFF7AA25C)),
    trunk: Color(0xFF7A6A58),
    leafTrunk: Color(0xFF85735F),
    rock: (Color(0xFFB4B5B0), Color(0xFF9FA19D)),
  );

  static const _belleville = SceneLook._(
    sky: Color(0xFFC2AE78),
    haze: Color(0xFFF0E2B8),
    ridgeFar: Color(0xFFCDB98A),
    ridgeNear: Color(0xFFA99C68),
    hillsNear: Color(0xFFADA06B),
    ground: Color(0xFFBFAE74),
    road: Color(0xFFA08C69),
    roadAlt: Color(0xFF998562),
    line: Color(0xFFE9DAB0),
    post: Color(0xFF6B5136),
    postMark: Color(0xFFB5472E),
    land: {
      Land.meadow: (Color(0xFFA79C5B), Color(0xFFB0A564)),
      Land.field: (Color(0xFFD3AF5E), Color(0xFFDBB96A)),
      Land.forest: (Color(0xFF86834A), Color(0xFF8D8A50)),
      Land.settlement: (Color(0xFFC0AC7A), Color(0xFFC8B584)),
      Land.industrial: (Color(0xFFB3A27E), Color(0xFFBAAA87)),
      Land.water: (Color(0xFF7F9482), Color(0xFF879C89)),
      Land.rock: (Color(0xFFB8A684), Color(0xFFC1B08E)),
      Land.ice: (Color(0xFFEADFC2), Color(0xFFF0E6CC)),
      Land.sand: (Color(0xFFDFC68E), Color(0xFFE5CE99)),
      Land.wetland: (Color(0xFF8E9160), Color(0xFF969968)),
    },
    village: (Color(0xFFBCA876), Color(0xFFC4B180)),
    canopy: (Color(0xFF6B6B39), Color(0xFF73733F)),
    canopyEdge: (Color(0xFF5E5F33), Color(0xFF50512B)),
    lines: {
      LineKind.highway: Color(0xFFA08C69),
      LineKind.mainRoad: Color(0xFFA08C69),
      LineKind.road: Color(0xFFAC9874),
      LineKind.lane: Color(0xFFAC9874),
      LineKind.track: Color(0xFFCDB180),
      LineKind.path: Color(0xFFD6BD8E),
      LineKind.rail: Color(0xFF7D6649),
      LineKind.river: Color(0xFF7F9482),
      LineKind.stream: Color(0xFF7F9482),
    },
    walls: [
      (Color(0xFFE3CB96), Color(0xFFC2A56E)),
      (Color(0xFFD6B57C), Color(0xFFB08D58)),
      (Color(0xFFCDBE98), Color(0xFFA89870)),
      (Color(0xFFD9A67C), Color(0xFFB47F58)),
    ],
    tiledRoof: (Color(0xFF9E5A3C), Color(0xFF82472F)),
    slateRoof: (Color(0xFF66685C), Color(0xFF53554A)),
    flatRoof: Color(0xFF8B7B5C),
    window: Color(0xFF5A4B36),
    railing: (Color(0xFF9C875F), Color(0xFF5B4630)),
    conifer: (Color(0xFF6E7142), Color(0xFF565930)),
    coniferFar: Color(0xFF626539),
    leaves: (Color(0xFF99924D), Color(0xFF7C7639)),
    trunk: Color(0xFF6B5136),
    leafTrunk: Color(0xFFB39F74),
    rock: (Color(0xFFB09D7A), Color(0xFF8E7C5D)),
    ink: Color(0xFF35261A),
  );

  static const _night = SceneLook._(
    sky: Color(0xFF070C1C),
    haze: Color(0xFF2C3E60),
    ridgeFar: Color(0xFF22314F),
    ridgeNear: Color(0xFF1A2740),
    hillsNear: Color(0xFF19263C),
    ground: Color(0xFF1E2D42),
    road: Color(0xFF242A37),
    roadAlt: Color(0xFF212733),
    line: Color(0xFF747E92),
    post: Color(0xFF6A7488),
    postMark: Color(0xFFFFD9A0),
    land: {
      Land.meadow: (Color(0xFF17282C), Color(0xFF1A2C30)),
      Land.field: (Color(0xFF2A2B2E), Color(0xFF2E2F32)),
      Land.forest: (Color(0xFF122126), Color(0xFF14242A)),
      Land.settlement: (Color(0xFF1F2A33), Color(0xFF222D37)),
      Land.industrial: (Color(0xFF232935), Color(0xFF262C39)),
      Land.water: (Color(0xFF1D3A5C), Color(0xFF1F3D60)),
      Land.rock: (Color(0xFF2A303D), Color(0xFF2E3441)),
      Land.ice: (Color(0xFF4A5B78), Color(0xFF4E607E)),
      Land.sand: (Color(0xFF33343A), Color(0xFF37383E)),
      Land.wetland: (Color(0xFF16282F), Color(0xFF182C33)),
    },
    village: (Color(0xFF1F2A33), Color(0xFF222D37)),
    canopy: (Color(0xFF0F1D24), Color(0xFF112027)),
    canopyEdge: (Color(0xFF0D191F), Color(0xFF0A1419)),
    lines: {
      LineKind.highway: Color(0xFF2B3240),
      LineKind.mainRoad: Color(0xFF2B3240),
      LineKind.road: Color(0xFF2E3543),
      LineKind.lane: Color(0xFF2E3543),
      LineKind.track: Color(0xFF333740),
      LineKind.path: Color(0xFF363A43),
      LineKind.rail: Color(0xFF2F333C),
      LineKind.river: Color(0xFF1D3A5C),
      LineKind.stream: Color(0xFF1D3A5C),
    },
    walls: [
      (Color(0xFF39435A), Color(0xFF2B3347)),
      (Color(0xFF3E4456), Color(0xFF2F3444)),
      (Color(0xFF353E52), Color(0xFF282F41)),
      (Color(0xFF413F50), Color(0xFF312F3F)),
    ],
    tiledRoof: (Color(0xFF2E2731), Color(0xFF241F29)),
    slateRoof: (Color(0xFF222A3A), Color(0xFF1B2230)),
    flatRoof: Color(0xFF262E3E),
    window: Color(0xFF151C2B),
    railing: (Color(0xFF353D4E), Color(0xFF4A5468)),
    conifer: (Color(0xFF152A2E), Color(0xFF0E1E22)),
    coniferFar: Color(0xFF122529),
    leaves: (Color(0xFF1D3132), Color(0xFF152526)),
    trunk: Color(0xFF1B1D22),
    leafTrunk: Color(0xFF23252B),
    rock: (Color(0xFF353C4B), Color(0xFF282E3B)),
    night: true,
  );
}
