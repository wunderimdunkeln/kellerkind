import '../coach/ftp_test.dart';
import '../workouts/workout.dart';
import 'workout_player.dart';

/// Beendet den Rampentest, sobald nichts mehr geht (Stillstand oder länger
/// als 15 s unter 50 % des Ziels), und springt direkt ins Ausfahren.
/// Hört nur auf den Player; bei anderen Workouts tut er nichts.
class RampTestGuard {
  RampTestGuard(this.player) {
    if (ftpTestMethodOf(player.workout) != FtpTestMethod.ramp) return;
    final segs = player.workout.segments;
    final cooldown = segs.lastIndexWhere((s) => s.kind != SegmentKind.work);
    final lastWork = segs.lastIndexWhere((s) => s.kind == SegmentKind.work);
    if (cooldown <= lastWork) return;
    _cooldown = cooldown;
    _lastElapsed = player.elapsed;
    player.addListener(_tick);
  }

  final WorkoutPlayer player;
  final _detector = RampAbortDetector();
  int? _cooldown;
  double _lastElapsed = 0;

  /// True once the test was ended early.
  bool aborted = false;

  void _tick() {
    final dtSec = player.elapsed - _lastElapsed;
    _lastElapsed = player.elapsed;
    if (aborted || player.state != PlayerState.running) return;
    final seg = player.currentSegment;
    if (seg == null || seg.kind != SegmentKind.work) {
      _detector.reset();
      return;
    }
    // A skip moves time in one jump; that is no ridden time.
    final dt = dtSec > 0 && dtSec <= 2
        ? Duration(microseconds: (dtSec * 1e6).round())
        : Duration.zero;
    final abort = _detector.update(
      dt,
      target: player.targetWatts,
      power: player.readMetrics().power,
      stopped: player.stopped,
    );
    if (abort) {
      aborted = true;
      player.skipToSegment(_cooldown!);
    }
  }

  void dispose() => player.removeListener(_tick);
}
