import 'package:material_ui/material_ui.dart';

import '../workouts/workout.dart';
import 'zones.dart';

/// Interval chart of a workout. Bar height is % FTP, colour is the zone.
/// With [progressSec] set, ridden time is drawn brighter and a cursor marks
/// the current position.
class WorkoutProfile extends StatelessWidget {
  const WorkoutProfile({
    super.key,
    required this.workout,
    this.progressSec,
    this.height = 120,
  });

  final Workout workout;
  final double? progressSec;
  final double height;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: height,
    width: double.infinity,
    child: CustomPaint(
      painter: _ProfilePainter(
        workout,
        progressSec,
        Theme.of(context).colorScheme.onSurface,
      ),
    ),
  );
}

class _ProfilePainter extends CustomPainter {
  _ProfilePainter(this.workout, this.progress, this.cursorColor);

  final Workout workout;
  final double? progress;
  final Color cursorColor;

  static const _maxFraction = 1.6;
  static const _freeFraction = 0.5;

  @override
  void paint(Canvas canvas, Size size) {
    final total = workout.durationSec.toDouble();
    double x(double t) => t / total * size.width;
    double y(double f) =>
        size.height - (f.clamp(0, _maxFraction) / _maxFraction) * size.height;

    var start = 0.0;
    for (final seg in workout.segments) {
      final end = start + seg.durationSec;
      final a = seg.powerStart ?? _freeFraction;
      final b = seg.powerEnd ?? _freeFraction;
      final ridden = progress != null && end <= progress!;
      final upcoming = progress != null && start >= progress!;
      final color = zoneColor(seg.isFree ? null : (a + b) / 2);
      final paint = Paint()
        ..color = color.withValues(
          alpha: upcoming ? 0.45 : (ridden ? 0.9 : 0.8),
        );
      final path = Path()
        ..moveTo(x(start), size.height)
        ..lineTo(x(start), y(a))
        ..lineTo(x(end), y(b))
        ..lineTo(x(end), size.height)
        ..close();
      canvas.drawPath(path, paint);
      start = end;
    }

    // 100 % FTP guide line.
    final guide = Paint()
      ..color = cursorColor.withValues(alpha: 0.25)
      ..strokeWidth = 1;
    canvas.drawLine(Offset(0, y(1)), Offset(size.width, y(1)), guide);

    if (progress != null) {
      final px = x(progress!.clamp(0, total));
      canvas.drawLine(
        Offset(px, 0),
        Offset(px, size.height),
        Paint()
          ..color = cursorColor
          ..strokeWidth = 2,
      );
    }
  }

  @override
  bool shouldRepaint(_ProfilePainter old) =>
      old.progress != progress || old.workout != workout;
}
