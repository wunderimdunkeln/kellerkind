import 'package:material_ui/material_ui.dart';

/// The tiles of the training overlay. Each one can be moved on its own.
enum HudTile {
  interval('Intervall'),
  total('Gesamtzeit'),
  power('Leistung'),
  heartRate('Puls'),
  cadence('Trittfrequenz'),
  profile('Profil'),
  cue('Hinweise'),

  /// Where a workout is on its route; only when it is ridden on one.
  route('Strecke'),
  controls('Steuerung'),

  /// The start card before the ride begins. Fixed in the middle.
  start('Start');

  const HudTile(this.label);
  final String label;

  bool get movable => this != start;

  /// Information tiles follow the size slider; buttons don't.
  bool get scales => this != controls && this != start;
}

/// How the training overlay looks.
enum HudStyle {
  /// Panels with labels, a full workout profile at the bottom.
  tiles('Kacheln'),

  /// Only the numbers on a small backing and a flat profile strip along
  /// the bottom edge, so the middle of the screen stays free for a video.
  minimal('Minimal');

  const HudStyle(this.label);
  final String label;
}

/// Where the rider put the overlay tiles, how big they are and how opaque.
///
/// Positions are the top left corner of a tile as a fraction of the
/// overlay's width and height, so they carry over between the big window and
/// the full-screen overlay and between screens. A tile without a saved
/// position sits at its default place (see TrainingHud).
///
/// Dragging changes positions every frame; [saveRequests] only ticks when a
/// drag ends or a setting changes, so the settings file isn't written per
/// frame.
class HudLayout extends ChangeNotifier {
  HudLayout();

  static const double minScale = 0.6;
  static const double maxScale = 1.6;
  static const double defaultScale = 1.0;
  static const double minOpacity = 0.3;
  static const double defaultOpacity = 0.92;

  /// Saved positions, one set per [HudStyle].
  final Map<HudStyle, Map<HudTile, Offset>> _saved = {
    for (final st in HudStyle.values) st: {},
  };
  Map<HudTile, Offset> get _positions => _saved[_style]!;

  HudStyle _style = HudStyle.tiles;

  /// Which look the overlay has. Each look keeps its own tile positions.
  HudStyle get style => _style;
  set style(HudStyle v) {
    if (v == _style) return;
    _style = v;
    rects.clear();
    notifyListeners();
    _save();
  }

  double _scale = defaultScale;
  double _opacity = defaultOpacity;

  /// Ticks when the layout should be written to disk.
  final ValueNotifier<int> saveRequests = ValueNotifier(0);

  /// Size of the area the tiles were last laid out in, and where each tile
  /// ended up (logical pixels). Written by the layout, read when dragging.
  Size area = Size.zero;
  final Map<HudTile, Rect> rects = {};

  /// Size factor of all tiles, [minScale]..[maxScale].
  double get scale => _scale;
  set scale(double v) {
    final s = (v.clamp(minScale, maxScale) * 20).round() / 20;
    if (s == _scale) return;
    _scale = s;
    notifyListeners();
    _save();
  }

  /// Opacity of the tile backgrounds, [minOpacity]..1.
  double get opacity => _opacity;

  /// Changes [opacity] in percent steps.
  void adjustOpacity(int percent) {
    final next =
        ((_opacity * 100).round() + percent).clamp(
          (minOpacity * 100).round(),
          100,
        ) /
        100;
    if (next == _opacity) return;
    _opacity = next;
    notifyListeners();
    _save();
  }

  /// Saved position of [tile] as fractions, or null for the default place.
  Offset? positionOf(HudTile tile) => _positions[tile];

  bool get isDefault =>
      _positions.isEmpty &&
      _scale == defaultScale &&
      _opacity == defaultOpacity;

  /// Moves [tile] by [delta] logical pixels, keeping it inside [area].
  void moveBy(HudTile tile, Offset delta) {
    final r = rects[tile];
    if (r == null || area.isEmpty || !tile.movable) return;
    final left = (r.left + delta.dx).clamp(
      0.0,
      (area.width - r.width).clamp(0.0, double.infinity),
    );
    final top = (r.top + delta.dy).clamp(
      0.0,
      (area.height - r.height).clamp(0.0, double.infinity),
    );
    rects[tile] = Rect.fromLTWH(left, top, r.width, r.height);
    _positions[tile] = Offset(left / area.width, top / area.height);
    notifyListeners();
  }

  /// Call when a drag ends.
  void commit() => _save();

  /// Every tile of the current [style] back to its default place, default
  /// size and opacity. The style itself stays.
  void reset() {
    if (isDefault) return;
    _positions.clear();
    _scale = defaultScale;
    _opacity = defaultOpacity;
    notifyListeners();
    _save();
  }

  void _save() => saveRequests.value++;

  static String _key(HudStyle st) =>
      st == HudStyle.tiles ? 'tiles' : '${st.name}Tiles';

  Map<String, dynamic> toJson() => {
    'style': _style.name,
    'scale': _scale,
    'opacity': _opacity,
    for (final st in HudStyle.values)
      _key(st): {
        for (final e in _saved[st]!.entries)
          e.key.name: [e.value.dx, e.value.dy],
      },
  };

  /// Takes what it understands from [j] and ignores the rest.
  void applyJson(Object? j) {
    if (j is! Map) return;
    final s = j['scale'];
    if (s is num) _scale = s.toDouble().clamp(minScale, maxScale);
    final o = j['opacity'];
    if (o is num) _opacity = o.toDouble().clamp(minOpacity, 1.0);
    final st = j['style'];
    for (final v in HudStyle.values) {
      if (v.name == st) _style = v;
    }
    for (final v in HudStyle.values) {
      _applyTiles(_saved[v]!, j[_key(v)]);
    }
    notifyListeners();
  }

  static void _applyTiles(Map<HudTile, Offset> into, Object? tiles) {
    if (tiles is Map) {
      into.clear();
      for (final t in HudTile.values) {
        final p = tiles[t.name];
        if (t.movable &&
            p is List &&
            p.length == 2 &&
            p[0] is num &&
            p[1] is num) {
          into[t] = Offset(
            (p[0] as num).toDouble().clamp(0.0, 1.0),
            (p[1] as num).toDouble().clamp(0.0, 1.0),
          );
        }
      }
    }
  }

  @override
  void dispose() {
    saveRequests.dispose();
    super.dispose();
  }
}
