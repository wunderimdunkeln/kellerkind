import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../routes/route_cues.dart';
import '../../routes/route_profile.dart';
import '../../theme/tokens.dart';

/// Elevation profile of a route, coloured by grade. Like in the workout
/// profile, what is still to come has the full colour and what is ridden
/// only a light tint.
class RouteElevation extends StatelessWidget {
  const RouteElevation({super.key, required this.route, this.progress});

  final RouteProfile route;

  /// 0..1, or null outside of a ride.
  final double? progress;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      size: Size.infinite,
      painter: _ElevationPainter(route, progress),
    ),
  );
}

class _ElevationPainter extends CustomPainter {
  _ElevationPainter(this.route, this.progress);
  final RouteProfile route;
  final double? progress;

  static const _column = 2.0;

  /// A flat route should look flat.
  static const _minRangeM = 80.0;

  @override
  void paint(Canvas canvas, Size size) {
    final columns = (size.width / _column).ceil();
    if (columns < 1) return;
    final range = math.max(route.highest - route.lowest, _minRangeM);
    final perColumn = route.lengthM / columns;
    final paint = Paint()..isAntiAlias = false;
    final now = progress;
    for (var i = 0; i < columns; i++) {
      final from = i * perColumn;
      final e = route.elevationAt(from + perColumn / 2);
      // Average over the column, so short bumps don't flicker in colour.
      final width = math.max(perColumn, 100.0);
      final grade =
          (route.elevationAt(from + width) - route.elevationAt(from)) /
          width *
          100;
      final zone = gradeZone(grade);
      final ridden = now != null && (i + 1) / columns <= now;
      final h = (0.12 + 0.83 * (e - route.lowest) / range) * size.height;
      canvas.drawRect(
        Rect.fromLTWH(i * _column, size.height - h, _column, h),
        paint..color = ridden ? zone.tint : zone.color,
      );
    }
    if (now != null) {
      canvas.drawRect(
        Rect.fromLTWH(
          (now * size.width - 1).clamp(0.0, math.max(0, size.width - 2)),
          0,
          2,
          size.height,
        ),
        paint..color = KkColors.accent,
      );
    }
  }

  @override
  bool shouldRepaint(_ElevationPainter old) =>
      old.route != route || old.progress != progress;
}
