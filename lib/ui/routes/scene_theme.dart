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

  /// Inspired by the drawn world of "Les Triplettes de Belleville": turquoise
  /// sky, ochre land, loose ink lines, broken roads with chalk writing, crooked
  /// houses much too tall. No figures or places from the film.
  belleville(
    'Belleville',
    'Zeichentrick mit türkisem Himmel, rissigen Straßen und schiefen Häusern',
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
    this.horizon,
    this.ink,
    this.night = false,
  });

  final Color sky;

  /// The sky at the horizon; distant things fade into it.
  final Color haze;

  /// Colour of the sky at the horizon where it is not the [haze].
  final Color? horizon;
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

  /// With ink the scene is a drawing: outlines, tall crooked houses, dry
  /// scrubby trees, broken roads and telegraph poles.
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

  /// Colours after stills of the mountain stages and the city in the film.
  static const _belleville = SceneLook._(
    sky: Color(0xFF72BAA8),
    horizon: Color(0xFFC3DDAF),
    haze: Color(0xFFDDD09A),
    ridgeFar: Color(0xFFD9BE7C),
    ridgeNear: Color(0xFFCDA85E),
    hillsNear: Color(0xFFCFAC62),
    ground: Color(0xFFCDAA62),
    road: Color(0xFFB39467),
    roadAlt: Color(0xFFB09164),
    line: Color(0xFFEDE3C4),
    post: Color(0xFF6B4A30),
    postMark: Color(0xFFB5472E),
    land: {
      Land.meadow: (Color(0xFFC09F54), Color(0xFFC3A358)),
      Land.field: (Color(0xFFDBAE56), Color(0xFFDEB25B)),
      Land.forest: (Color(0xFFA98645), Color(0xFFAC8A49)),
      Land.settlement: (Color(0xFFCBA163), Color(0xFFCEA567)),
      Land.industrial: (Color(0xFFB8966A), Color(0xFFBB996D)),
      Land.water: (Color(0xFF5FA293), Color(0xFF64A797)),
      Land.rock: (Color(0xFFD59A4C), Color(0xFFD99F52)),
      Land.ice: (Color(0xFFE8E2C0), Color(0xFFECE6C6)),
      Land.sand: (Color(0xFFE2BE72), Color(0xFFE5C278)),
      Land.wetland: (Color(0xFF98915A), Color(0xFF9B945D)),
    },
    village: (Color(0xFFCBA163), Color(0xFFCEA567)),
    canopy: (Color(0xFF93793A), Color(0xFF967C3D)),
    canopyEdge: (Color(0xFF7D6A33), Color(0xFF6E6230)),
    lines: {
      LineKind.highway: Color(0xFFB39467),
      LineKind.mainRoad: Color(0xFFB39467),
      LineKind.road: Color(0xFFBC9E70),
      LineKind.lane: Color(0xFFBC9E70),
      LineKind.track: Color(0xFFD9B878),
      LineKind.path: Color(0xFFDFC284),
      LineKind.rail: Color(0xFF7A5B3C),
      LineKind.river: Color(0xFF5FA293),
      LineKind.stream: Color(0xFF5FA293),
    },
    walls: [
      (Color(0xFFE2C78E), Color(0xFFB2935A)),
      (Color(0xFFDDAE66), Color(0xFFAF7D40)),
      (Color(0xFFE6D8B4), Color(0xFFB9A578)),
      (Color(0xFFD69A74), Color(0xFFA5694A)),
      (Color(0xFFCF8350), Color(0xFF9A5530)),
    ],
    tiledRoof: (Color(0xFFB8643A), Color(0xFF8A4326)),
    slateRoof: (Color(0xFF5B7168), Color(0xFF455850)),
    flatRoof: Color(0xFF8B7350),
    window: Color(0xFF3F3324),
    railing: (Color(0xFF7E9385), Color(0xFF57685D)),
    conifer: (Color(0xFF7D7A3A), Color(0xFF555426)),
    coniferFar: Color(0xFF6B6932),
    leaves: (Color(0xFFC1903C), Color(0xFF8B5F27)),
    trunk: Color(0xFF5E4028),
    leafTrunk: Color(0xFF8C6A45),
    rock: (Color(0xFFD9964A), Color(0xFF9E5B2C)),
    ink: Color(0xFF2E1C10),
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
