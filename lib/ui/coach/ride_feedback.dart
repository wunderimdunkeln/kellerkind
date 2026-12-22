import 'package:material_ui/material_ui.dart';

import '../../app_state.dart';
import '../../coach/difficulty.dart';
import '../../coach/ftp_test.dart';
import '../../coach/generator.dart';
import '../../coach/history.dart';
import '../../coach/rpe.dart';
import '../../player/workout_player.dart';
import '../../theme/tokens.dart';
import '../../workouts/workout.dart';

/// Speichert eine beendete Fahrt im Trainingsverlauf und fragt die RPE ab
/// (wie anstrengend, 1–10). Daraus lernt der Trainingsberater die
/// Fortschrittsstufen und passt die Vorschläge der nächsten Tage an.
///
/// Nach einem Workout lässt sich dieses auch als gut oder schlecht bewerten,
/// und ein abgeschlossenes generiertes kommt in die Bibliothek.
class RideFeedback extends StatefulWidget {
  const RideFeedback({
    super.key,
    required this.app,
    required this.rideOf,
    this.what = 'die Fahrt',
  }) : player = null;

  /// Nach einem Workout.
  RideFeedback.workout({
    super.key,
    required this.app,
    required WorkoutPlayer this.player,
  }) : rideOf = (({feeling, rpe}) =>
           completedRideOf(player, feeling: feeling, rpe: rpe)),
       what = player.workout.category == WorkoutCategory.test
           ? 'der Test'
           : 'das Training';

  final AppState app;

  /// Der Player des Workouts, null nach einer Strecke.
  final WorkoutPlayer? player;

  /// Baut den Verlaufseintrag; null, wenn die Fahrt zu kurz war.
  final CompletedRide? Function({RideFeeling? feeling, int? rpe}) rideOf;

  /// Wonach gefragt wird: „Wie anstrengend war …?“
  final String what;

  @override
  State<RideFeedback> createState() => _RideFeedbackState();
}

/// Ab diesem Anteil gilt ein Workout als abgeschlossen.
const _completed = 0.9;

double _fractionOf(WorkoutPlayer p) =>
    (p.elapsed / p.workout.durationSec).clamp(0.0, 1.0);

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
  final fraction = _fractionOf(player);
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
    level: fraction >= _completed || feeling == RideFeeling.failed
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

class _RideFeedbackState extends State<RideFeedback>
    with AutomaticKeepAliveClientMixin {
  CompletedRide? _saved;

  /// Hinweis zum Speichern eines generierten Workouts.
  String? _libraryNote;

  /// Sonst gingen die Angaben beim Scrollen verloren.
  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    // Sofort speichern, damit die Fahrt auch ohne Antwort im Verlauf landet.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _store();
      _keepGenerated();
    });
  }

  /// Ein abgeschlossenes generiertes Workout kommt in die Bibliothek.
  Future<void> _keepGenerated() async {
    final p = widget.player;
    if (p == null ||
        _saved == null ||
        !isGenerated(p.workout) ||
        _fractionOf(p) < _completed) {
      return;
    }
    final custom = widget.app.customWorkouts;
    if (custom.byId(p.workout.id) != null) return;
    String note;
    try {
      await custom.keepGenerated(p.workout);
      note =
          'Das generierte Workout „${p.workout.name}“ ist jetzt in deiner '
          'Bibliothek.';
    } on Object catch (e) {
      note =
          'Das Workout konnte nicht in der Bibliothek gespeichert werden: $e';
    }
    if (mounted) setState(() => _libraryNote = note);
  }

  int? get _rpe => _saved?.rpe;
  bool get _failed => _saved?.feeling == RideFeeling.failed;

  void _store({int? rpe, bool? failed, bool? Function()? liked}) {
    final fresh = widget.rideOf(
      rpe: rpe ?? _rpe,
      feeling: (failed ?? _failed) ? RideFeeling.failed : null,
    );
    if (fresh == null) return;
    var ride = fresh.rated(liked == null ? _saved?.liked : liked());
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
    super.build(context);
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
          if (widget.player != null) ...[
            const SizedBox(height: KkSpace.l),
            Text('Wie fandest du das Workout?', style: t.titleMedium),
            const SizedBox(height: KkSpace.s),
            Wrap(
              spacing: KkSpace.s,
              children: [
                for (final (value, label, icon) in const [
                  (true, 'Gut', Icons.thumb_up_outlined),
                  (false, 'Schlecht', Icons.thumb_down_outlined),
                ])
                  ChoiceChip(
                    key: ValueKey('liked-$value'),
                    avatar: Icon(icon, size: 18),
                    label: Text(label),
                    selected: _saved?.liked == value,
                    showCheckmark: false,
                    // Noch einmal tippen nimmt die Bewertung zurück.
                    onSelected: (on) => _store(liked: () => on ? value : null),
                  ),
              ],
            ),
            const SizedBox(height: KkSpace.xs),
            Text(
              'Gut bewertete Workouts schlägt Kellerkind eher wieder vor, '
              'schlecht bewertete nicht mehr.',
              style: t.bodySmall?.copyWith(color: KkColors.inkMuted),
            ),
          ],
          if (_libraryNote case final note?) ...[
            const SizedBox(height: KkSpace.l),
            Text(note, style: t.bodyMedium),
          ],
        ],
      ),
    );
  }
}
