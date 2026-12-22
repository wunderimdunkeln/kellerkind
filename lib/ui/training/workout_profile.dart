import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../theme/tokens.dart';
import 'hud_data.dart';

/// Block chart of a workout: each segment drawn as a zone-coloured area,
/// what is still to come in full colour, the ridden part as a light tint,
/// plus an FTP line and a marker at the current position. Ramps change
/// colour where they cross into another zone.
///
/// With a [trace] the measured power and heart rate are drawn as lines over
/// the ridden part, power in the colour of its zone. Power shares the scale
/// of the blocks, so it can be compared with the plan; heart rate uses its
/// own fixed scale ([minHeartRate] to [maxHeartRate] over the full height).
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
      final path = Path()
        ..moveTo(x0, size.height)
        ..lineTo(x0, y(s.start))
        ..lineTo(x1, y(s.end))
        ..lineTo(x1, size.height)
        ..close();
      final color = _zonePaint(s, x0, x1, (z) => z.color);
      final tint = _zonePaint(s, x0, x1, (z) => z.tint);

      if (cutX == null || cutX <= x0) {
        canvas.drawPath(path, color);
      } else if (cutX >= x1) {
        canvas.drawPath(path, tint);
      } else {
        // The current block: tint up to the marker, colour after it.
        canvas.save();
        canvas.clipRect(Rect.fromLTRB(x0, 0, cutX, size.height));
        canvas.drawPath(path, tint);
        canvas.restore();
        canvas.save();
        canvas.clipRect(Rect.fromLTRB(cutX, 0, x1, size.height));
        canvas.drawPath(path, color);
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
      final heartRate = _traceOf(secPerPx, (s) => s.heartRate?.toDouble());
      _drawHeartRate(
        canvas,
        heartRate,
        (hr) => size.height * (1 - (hr - WorkoutProfile.minHeartRate) / range),
        size,
      );
      if (ftp > 0) {
        final power = _traceOf(
          secPerPx,
          (s) => s.power == null ? null : s.power! / ftp,
        );
        _drawPower(canvas, power, y, size);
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

  /// Fill of a block between [x0] and [x1]: its zone's colour, or for a ramp
  /// a hard change of colour at every zone boundary it crosses.
  static Paint _zonePaint(
    HudSegment s,
    double x0,
    double x1,
    Color Function(PowerZone) of,
  ) {
    final pieces = zonePieces(s.start, s.end);
    if (pieces.length == 1 || x1 <= x0) {
      return Paint()..color = of(pieces.first.zone);
    }
    return Paint()
      ..shader = ui.Gradient.linear(
        Offset(x0, 0),
        Offset(x1, 0),
        [
          for (final p in pieces) ...[of(p.zone), of(p.zone)],
        ],
        [
          for (final p in pieces) ...[p.from, p.to],
        ],
      );
  }

  /// The measured values of [trace] as connected runs of (x, value). Samples
  /// are averaged over a few seconds (at least two pixels), which calms the
  /// jitter of raw power. Missing values and skipped parts end a run.
  List<List<(double, double)>> _traceOf(
    double secPerPx,
    double? Function(HudSample) valueOf,
  ) {
    final bucketSec = math.max(3, (2 * secPerPx).ceil());
    final runs = <List<(double, double)>>[];
    int? lastBucket;
    var i = 0;
    while (i < trace.length) {
      final bucket = trace[i].t ~/ bucketSec;
      var sumT = 0.0;
      var sum = 0.0;
      var n = 0;
      for (; i < trace.length && trace[i].t ~/ bucketSec == bucket; i++) {
        final v = valueOf(trace[i]);
        if (v == null) continue;
        sumT += trace[i].t + 0.5;
        sum += v;
        n++;
      }
      if (n == 0) continue;
      if (lastBucket != bucket - 1) runs.add([]);
      runs.last.add((sumT / n / secPerPx, sum / n));
      lastBucket = bucket;
    }
    return runs;
  }

  static Paint _line(Color color, double width) => Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  /// Values off the scale (a sprint) stay visible at the edge.
  static double _inside(double y, double stroke, Size size) =>
      y.clamp(stroke / 2, size.height - stroke / 2);

  static Path _pathOf(
    List<(double, double)> run,
    double Function(double) yOf,
    double stroke,
    Size size,
  ) {
    final path = Path();
    for (final (i, (x, v)) in run.indexed) {
      final py = _inside(yOf(v), stroke, size);
      i == 0 ? path.moveTo(x, py) : path.lineTo(x, py);
    }
    return path;
  }

  void _drawHeartRate(
    Canvas canvas,
    List<List<(double, double)>> runs,
    double Function(double) yOf,
    Size size,
  ) {
    const stroke = 1.5;
    for (final run in runs) {
      canvas.drawPath(
        _pathOf(run, yOf, stroke, size),
        _line(KkColors.heartRateTrace, stroke),
      );
    }
  }

  /// Power in the colour of the zone it is in, on a dark outline so that
  /// pale zones stay readable on the tinted blocks.
  void _drawPower(
    Canvas canvas,
    List<List<(double, double)>> runs,
    double Function(double) yOf,
    Size size,
  ) {
    const outline = 4.0;
    const stroke = 2.0;
    for (final run in runs) {
      canvas.drawPath(
        _pathOf(run, yOf, outline, size),
        _line(KkColors.powerTrace, outline),
      );
      for (var i = 1; i < run.length; i++) {
        final (x0, v0) = run[i - 1];
        final (x1, v1) = run[i];
        Offset at(double f) => Offset(
          x0 + (x1 - x0) * f,
          _inside(yOf(v0 + (v1 - v0) * f), outline, size),
        );
        for (final p in zonePieces(v0, v1)) {
          canvas.drawLine(at(p.from), at(p.to), _line(p.zone.color, stroke));
        }
      }
    }
  }

  @override
  bool shouldRepaint(_ProfilePainter old) =>
      old.progress != progress ||
      old.segments != segments ||
      old.showFtpLine != showFtpLine ||
      old.ftp != ftp ||
      old.trace.length != trace.length;
}

/// A straight change of power from [start] to [end] (fractions of FTP), cut
/// where it crosses into another zone. `from` and `to` are positions along
/// the way, 0..1.
List<({double from, double to, PowerZone zone})> zonePieces(
  double start,
  double end,
) {
  final cuts = [
    0.0,
    for (final z in PowerZone.values)
      if (z.from > math.min(start, end) && z.from < math.max(start, end))
        (z.from - start) / (end - start),
    1.0,
  ]..sort();
  return [
    for (var i = 1; i < cuts.length; i++)
      (
        from: cuts[i - 1],
        to: cuts[i],
        zone: PowerZone.of(start + (end - start) * (cuts[i - 1] + cuts[i]) / 2),
      ),
  ];
}

/// Short line like a trace of [WorkoutProfile]. Put next to the label of the
/// value, it serves as the legend of the profile.
class TraceKey extends StatelessWidget {
  const TraceKey.heartRate({super.key}) : _power = false;

  /// Several zone colours on the dark outline of the power line.
  const TraceKey.power({super.key}) : _power = true;

  final bool _power;

  static const _zones = [PowerZone.z2, PowerZone.z3, PowerZone.z4];

  @override
  Widget build(BuildContext context) => _power
      ? Container(
          width: 20,
          height: 4,
          padding: const EdgeInsets.all(1),
          color: KkColors.powerTrace,
          child: Row(
            children: [
              for (final z in _zones)
                Expanded(
                  child: ColoredBox(
                    color: z.color,
                    child: const SizedBox.expand(),
                  ),
                ),
            ],
          ),
        )
      : Container(width: 12, height: 2, color: KkColors.heartRateTrace);
}
