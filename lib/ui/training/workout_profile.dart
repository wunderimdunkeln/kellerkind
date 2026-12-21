import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../theme/tokens.dart';
import 'hud_data.dart';

/// Block chart of a workout: each segment drawn as a zone-coloured area,
/// what is still to come in full colour, the ridden part greyed out, plus an
/// FTP line and a marker at the current position.
///
/// With a [trace] the measured power and heart rate are drawn as lines over
/// the ridden part. Power shares the scale of the blocks, so it can be
/// compared with the plan; heart rate uses its own fixed scale
/// ([minHeartRate] to [maxHeartRate] over the full height).
class WorkoutProfile extends StatelessWidget {
  const WorkoutProfile({
    super.key,
    required this.segments,
    this.progress,
    this.showFtpLine = true,
    this.trace = const [],
    this.ftp = 0,
  });

  final List<HudSegment> segments;

  /// 0..1, null for a static preview without a position marker.
  final double? progress;
  final bool showFtpLine;

  /// Measured values so far, ordered by time.
  final List<HudSample> trace;

  /// Turns the watts of [trace] into the FTP fractions of the blocks.
  /// Without it no power line is drawn.
  final int ftp;

  static const double minHeartRate = 40;
  static const double maxHeartRate = 200;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _ProfilePainter(segments, progress, showFtpLine, trace, ftp),
      child: const SizedBox.expand(),
    );
  }
}

class _ProfilePainter extends CustomPainter {
  _ProfilePainter(
    this.segments,
    this.progress,
    this.showFtpLine,
    this.trace,
    this.ftp,
  );

  final List<HudSegment> segments;
  final double? progress;
  final bool showFtpLine;
  final List<HudSample> trace;
  final int ftp;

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

      if (cutX == null || cutX <= x0) {
        canvas.drawPath(path, Paint()..color = zone.color);
      } else if (cutX >= x1) {
        canvas.drawPath(path, Paint()..color = KkColors.ridden);
      } else {
        // The current block: grey up to the marker, colour after it.
        canvas.save();
        canvas.clipRect(Rect.fromLTRB(x0, 0, cutX, size.height));
        canvas.drawPath(path, Paint()..color = KkColors.ridden);
        canvas.restore();
        canvas.save();
        canvas.clipRect(Rect.fromLTRB(cutX, 0, x1, size.height));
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

    if (trace.isNotEmpty) {
      const range = WorkoutProfile.maxHeartRate - WorkoutProfile.minHeartRate;
      final secPerPx = totalMs / 1000 / size.width;
      _drawTrace(canvas, size, secPerPx, KkColors.heartRateTrace, (s) {
        final hr = s.heartRate;
        if (hr == null) return null;
        return size.height * (1 - (hr - WorkoutProfile.minHeartRate) / range);
      });
      if (ftp > 0) {
        _drawTrace(canvas, size, secPerPx, KkColors.powerTrace, (s) {
          final w = s.power;
          return w == null ? null : y(w / ftp);
        });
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

  /// Draws one measured value as a line. Samples are averaged over a few
  /// seconds (at least two pixels), which calms the jitter of raw power.
  /// Missing values and skipped parts leave a gap.
  void _drawTrace(
    Canvas canvas,
    Size size,
    double secPerPx,
    Color color,
    double? Function(HudSample) yOf,
  ) {
    const stroke = 1.5;
    final bucketSec = math.max(3, (2 * secPerPx).ceil());
    final path = Path();
    int? lastBucket;
    var i = 0;
    while (i < trace.length) {
      final bucket = trace[i].t ~/ bucketSec;
      var sumT = 0.0;
      var sumY = 0.0;
      var n = 0;
      for (; i < trace.length && trace[i].t ~/ bucketSec == bucket; i++) {
        final v = yOf(trace[i]);
        if (v == null) continue;
        sumT += trace[i].t + 0.5;
        sumY += v;
        n++;
      }
      if (n == 0) continue;
      final x = sumT / n / secPerPx;
      // Values off the scale (a sprint) stay visible at the edge.
      final py = (sumY / n).clamp(stroke / 2, size.height - stroke / 2);
      if (lastBucket == bucket - 1) {
        path.lineTo(x, py);
      } else {
        path.moveTo(x, py);
      }
      lastBucket = bucket;
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_ProfilePainter old) =>
      old.progress != progress ||
      old.segments != segments ||
      old.showFtpLine != showFtpLine ||
      old.ftp != ftp ||
      old.trace.length != trace.length;
}

/// Short line in the colour of a [WorkoutProfile] trace. Put next to the
/// label of the value, it serves as the legend of the profile.
class TraceKey extends StatelessWidget {
  const TraceKey(this.color, {super.key});

  final Color color;

  @override
  Widget build(BuildContext context) =>
      Container(width: 12, height: 2, color: color);
}
