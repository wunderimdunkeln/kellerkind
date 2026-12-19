import 'package:material_ui/material_ui.dart';

import '../../app_state.dart';
import '../../coach/difficulty.dart';
import '../../coach/ftp_test.dart';
import '../../coach/history.dart';
import '../../player/workout_player.dart';
import '../../theme/tokens.dart';
import '../../workouts/workout.dart';

/// Speichert eine beendete Fahrt im Trainingsverlauf und fragt, wie sie sich
/// angefühlt hat. Daraus lernt der Trainingsberater die Fortschrittsstufen.
class RideFeedback extends StatefulWidget {
  const RideFeedback({super.key, required this.app, required this.player});

  final AppState app;
  final WorkoutPlayer player;

  @override
  State<RideFeedback> createState() => _RideFeedbackState();
}

/// Baut den Verlaufseintrag. Nur wer mindestens 90 % gefahren ist, bekommt
/// die Stufe des Workouts angerechnet.
CompletedRide? completedRideOf(
  WorkoutPlayer player, {
  RideFeeling? feeling,
  DateTime? now,
}) {
  final w = player.workout;
  final done = player.summary.durationSec;
  if (done < 300) return null;
  final fraction = (player.elapsed / w.durationSec).clamp(0.0, 1.0);
  final start =
      player.recording?.start ??
      (now ?? DateTime.now()).subtract(Duration(seconds: done));
  final tss = player.summary.tss?.toDouble() ?? (w.tss ?? 0) * fraction;
  return CompletedRide(
    date: start,
    workoutId: w.id,
    category: w.category,
    durationSec: done,
    tss: tss,
    level: fraction >= 0.9 || feeling == RideFeeling.failed
        ? DifficultyScale.defaults().level(w)
        : null,
    feeling: feeling,
    ftp: player.ftp,
    testFtp: ftpTestResultOf(player)?.ftp,
  );
}

/// Auswertung, falls die Fahrt ein FTP-Test war.
FtpTestResult? ftpTestResultOf(WorkoutPlayer player) => evaluateFtpTest(
  player.workout,
  player.samples.map((s) => (t: s.t, power: s.power)),
);

class _RideFeedbackState extends State<RideFeedback> {
  CompletedRide? _saved;

  @override
  void initState() {
    super.initState();
    // Sofort speichern, damit die Fahrt auch ohne Antwort im Verlauf landet.
    WidgetsBinding.instance.addPostFrameCallback((_) => _store(null));
  }

  void _store(RideFeeling? feeling) {
    final fresh = completedRideOf(widget.player, feeling: feeling);
    if (fresh == null) return;
    var ride = fresh;
    final h = widget.app.history;
    final prev = _saved;
    // Eine inzwischen übernommene Test-FTP bleibt als übernommen markiert.
    final accepted = h.value.rides.any(
      (r) =>
          r.testFtpAccepted &&
          r.workoutId == fresh.workoutId &&
          r.date.toUtc() == fresh.date.toUtc(),
    );
    if (accepted) ride = ride.copyWith(testFtpAccepted: true);
    final others = h.value.rides.where(
      (r) =>
          prev == null ||
          r.workoutId != prev.workoutId ||
          r.date.toUtc() != prev.date.toUtc(),
    );
    h.value = TrainingHistory([...others, ride]);
    setState(() => _saved = ride);
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.player.workout;
    if (widget.player.summary.durationSec < 300) {
      return const SizedBox.shrink();
    }
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: KkSpace.l),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Wie hat sich ${w.category == WorkoutCategory.test ? 'der Test' : 'das Training'} angefühlt?',
            style: t.titleMedium,
          ),
          const SizedBox(height: KkSpace.s),
          Wrap(
            spacing: KkSpace.s,
            runSpacing: KkSpace.s,
            children: [
              for (final f in RideFeeling.values)
                ChoiceChip(
                  label: Text(f.label),
                  selected: _saved?.feeling == f,
                  onSelected: (_) => _store(f),
                ),
            ],
          ),
          const SizedBox(height: KkSpace.xs),
          Text(
            'Der Trainingsvorschlag passt die Schwierigkeit daran an.',
            style: t.bodySmall?.copyWith(color: KkColors.inkMuted),
          ),
        ],
      ),
    );
  }
}
