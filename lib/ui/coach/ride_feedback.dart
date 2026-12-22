import 'package:material_ui/material_ui.dart';

import '../../app_state.dart';
import '../../coach/difficulty.dart';
import '../../coach/ftp_test.dart';
import '../../coach/history.dart';
import '../../coach/rpe.dart';
import '../../player/workout_player.dart';
import '../../theme/tokens.dart';
import '../../workouts/workout.dart';

/// Speichert eine beendete Fahrt im Trainingsverlauf und fragt die RPE ab
/// (wie anstrengend, 1–10). Daraus lernt der Trainingsberater die
/// Fortschrittsstufen und passt die Vorschläge der nächsten Tage an.
class RideFeedback extends StatefulWidget {
  const RideFeedback({
    super.key,
    required this.app,
    required this.rideOf,
    this.what = 'die Fahrt',
  });

  /// Nach einem Workout.
  RideFeedback.workout({
    super.key,
    required this.app,
    required WorkoutPlayer player,
  }) : rideOf = (({feeling, rpe}) =>
           completedRideOf(player, feeling: feeling, rpe: rpe)),
       what = player.workout.category == WorkoutCategory.test
           ? 'der Test'
           : 'das Training';

  final AppState app;

  /// Baut den Verlaufseintrag; null, wenn die Fahrt zu kurz war.
  final CompletedRide? Function({RideFeeling? feeling, int? rpe}) rideOf;

  /// Wonach gefragt wird: „Wie anstrengend war …?“
  final String what;

  @override
  State<RideFeedback> createState() => _RideFeedbackState();
}

/// Baut den Verlaufseintrag. Nur wer mindestens 90 % gefahren ist, bekommt
/// die Stufe des Workouts angerechnet.
CompletedRide? completedRideOf(
  WorkoutPlayer player, {
  RideFeeling? feeling,
  int? rpe,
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
    rpe: rpe,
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
    WidgetsBinding.instance.addPostFrameCallback((_) => _store());
  }

  int? get _rpe => _saved?.rpe;
  bool get _failed => _saved?.feeling == RideFeeling.failed;

  void _store({int? rpe, bool? failed}) {
    final fresh = widget.rideOf(
      rpe: rpe ?? _rpe,
      feeling: (failed ?? _failed) ? RideFeeling.failed : null,
    );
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
    if (widget.rideOf() == null) return const SizedBox.shrink();
    final t = Theme.of(context).textTheme;
    final rpe = _rpe;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: KkSpace.l),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Wie anstrengend war ${widget.what}?', style: t.titleMedium),
          const SizedBox(height: KkSpace.xs),
          Text(
            'RPE von 1 (sehr leicht) bis 10 (maximal), für die ganze Einheit.',
            style: t.bodySmall?.copyWith(color: KkColors.inkMuted),
          ),
          const SizedBox(height: KkSpace.s),
          Wrap(
            spacing: KkSpace.xs,
            runSpacing: KkSpace.xs,
            children: [
              for (final step in rpeScale)
                ChoiceChip(
                  key: ValueKey('rpe-${step.value}'),
                  label: Text('${step.value}'),
                  selected: rpe == step.value,
                  showCheckmark: false,
                  onSelected: (_) => _store(rpe: step.value),
                ),
            ],
          ),
          const SizedBox(height: KkSpace.s),
          Text(
            rpe == null
                ? 'Noch keine Angabe.'
                : '$rpe · ${rpeStep(rpe).label}: ${rpeStep(rpe).hint}',
            style: t.bodyMedium?.copyWith(
              color: rpe == null ? KkColors.inkFaint : KkColors.ink,
            ),
          ),
          const SizedBox(height: KkSpace.s),
          FilterChip(
            label: const Text('Nicht geschafft / abgebrochen'),
            selected: _failed,
            onSelected: (v) => _store(failed: v),
          ),
          const SizedBox(height: KkSpace.xs),
          Text(
            'Der Tagesvorschlag der nächsten Tage richtet sich danach: '
            'fühlt sich ein Training leichter an als erwartet, wird es '
            'schneller schwerer, mehrere harte Einheiten in Folge bringen '
            'mehr Erholung.',
            style: t.bodySmall?.copyWith(color: KkColors.inkMuted),
          ),
        ],
      ),
    );
  }
}
