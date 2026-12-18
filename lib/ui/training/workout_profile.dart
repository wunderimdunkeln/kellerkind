import 'package:material_ui/material_ui.dart';

import '../../theme/tokens.dart';
import 'hud_data.dart';

/// Block chart of a workout: each segment drawn as a zone-coloured area,
/// the ridden part in full colour, the rest as a light tint, plus an FTP line
/// and a marker at the current position.
class WorkoutProfile extends StatelessWidget {
  const WorkoutProfile({
    super.key,
    required this.segments,
    this.progress,
    this.showFtpLine = true,
  });

  final List<HudSegment> segments;

  /// 0..1, null for a static preview without a position marker.
  final double? progress;
  final bool showFtpLine;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _ProfilePainter(segments, progress, showFtpLine),
      child: const SizedBox.expand(),
    );
  }
}

class _ProfilePainter extends CustomPainter {
  _ProfilePainter(this.segments, this.progress, this.showFtpLine);

  final List<HudSegment> segments;
  final double? progress;
  final bool showFtpLine;

  @override
  void paint(Canvas canvas, Size size) {
    if (segments.isEmpty || size.isEmpty) return;
    final totalMs = segments.fold<int>(
      0,
      (s, e) => s + e.duration.inMilliseconds,
    );
    if (totalMs == 0) return;

    var maxFraction = 1.2;
    for (final s in segments) {
      if (s.start > maxFraction) maxFraction = s.start;
      if (s.end > maxFraction) maxFraction = s.end;
    }
    maxFraction *= 1.05;

    double y(double f) => size.height - (f / maxFraction) * size.height;
    final cutX = progress == null ? null : progress! * size.width;

    var t = 0;
    for (final s in segments) {
      final x0 = t / totalMs * size.width;
      t += s.duration.inMilliseconds;
      final x1 = t / totalMs * size.width;
      final zone = PowerZone.of((s.start + s.end) / 2);
      final path = Path()
        ..moveTo(x0, size.height)
        ..lineTo(x0, y(s.start))
        ..lineTo(x1, y(s.end))
        ..lineTo(x1, size.height)
        ..close();

      canvas.drawPath(path, Paint()..color = zone.tint);
      if (cutX != null && cutX > x0) {
        canvas.save();
        canvas.clipRect(Rect.fromLTRB(x0, 0, cutX.clamp(x0, x1), size.height));
        canvas.drawPath(path, Paint()..color = zone.color);
        canvas.restore();
      }
      // 1 px white gap between blocks keeps them readable.
      if (x1 - x0 > 3) {
        canvas.drawRect(
          Rect.fromLTWH(x1 - 1, 0, 1, size.height),
          Paint()..color = KkColors.surface,
        );
      }
    }

    if (showFtpLine) {
      final fy = y(1.0);
      final dash = Paint()
        ..color = KkColors.ink.withValues(alpha: 0.45)
        ..strokeWidth = 1;
      for (var x = 0.0; x < size.width; x += 8) {
        canvas.drawLine(Offset(x, fy), Offset(x + 4, fy), dash);
      }
    }

    if (cutX != null) {
      canvas.drawRect(
        Rect.fromLTWH(cutX - 1, 0, 2, size.height),
        Paint()..color = KkColors.ink,
      );
      // Small square head instead of a rounded dot.
      canvas.drawRect(
        Rect.fromCenter(center: Offset(cutX, 3), width: 8, height: 6),
        Paint()..color = KkColors.ink,
      );
    }
  }

  @override
  bool shouldRepaint(_ProfilePainter old) =>
      old.progress != progress ||
      old.segments != segments ||
      old.showFtpLine != showFtpLine;
}
