import 'dart:ui';

/// Splits the area covered by [rects] into rectangles that don't overlap.
///
/// The window shape is one polygon filled with the even-odd rule, so two
/// tiles lying on top of each other would cancel out where they overlap.
/// Coordinates are rounded to whole pixels.
List<Rect> disjointCover(List<Rect> rects) {
  final boxes = [
    for (final r in rects)
      if (r.width > 0 && r.height > 0)
        Rect.fromLTRB(
          r.left.floorToDouble(),
          r.top.floorToDouble(),
          r.right.ceilToDouble(),
          r.bottom.ceilToDouble(),
        ),
  ];
  if (boxes.isEmpty) return const [];
  final xs = {
    for (final b in boxes) ...[b.left, b.right],
  }.toList()..sort();
  final ys = {
    for (final b in boxes) ...[b.top, b.bottom],
  }.toList()..sort();
  final out = <Rect>[];
  for (var j = 0; j < ys.length - 1; j++) {
    final cy = (ys[j] + ys[j + 1]) / 2;
    double? runStart;
    for (var i = 0; i < xs.length - 1; i++) {
      final c = Offset((xs[i] + xs[i + 1]) / 2, cy);
      final covered = boxes.any((b) => b.contains(c));
      if (covered) {
        runStart ??= xs[i];
      } else if (runStart != null) {
        out.add(Rect.fromLTRB(runStart, ys[j], xs[i], ys[j + 1]));
        runStart = null;
      }
    }
    if (runStart != null) {
      out.add(Rect.fromLTRB(runStart, ys[j], xs.last, ys[j + 1]));
    }
  }
  return out;
}

/// One polygon that covers exactly [rects] when filled with the even-odd
/// rule: it starts at the window corner, walks around each rectangle and
/// returns to the corner on the same line. Lines walked there and back
/// cancel out, so only the rectangles remain.
List<Offset> regionPolygon(List<Rect> rects) {
  final pts = <Offset>[Offset.zero];
  for (final r in disjointCover(rects)) {
    pts.addAll([
      r.topLeft,
      r.topRight,
      r.bottomRight,
      r.bottomLeft,
      r.topLeft,
      Offset.zero,
    ]);
  }
  return pts;
}
