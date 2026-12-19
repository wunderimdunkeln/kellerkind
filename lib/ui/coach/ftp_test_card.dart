import 'package:material_ui/material_ui.dart';

import '../../app_state.dart';
import '../../coach/history.dart';
import '../../player/workout_player.dart';
import '../../theme/tokens.dart';
import 'ride_feedback.dart';

/// Nach einem FTP-Test: zeigt die berechnete FTP, fragt, ob sie ins Profil
/// übernommen werden soll, und zeigt den Verlauf der bisherigen Tests.
/// Bei anderen Workouts bleibt die Karte leer.
class FtpTestCard extends StatefulWidget {
  const FtpTestCard({super.key, required this.app, required this.player});

  final AppState app;
  final WorkoutPlayer player;

  @override
  State<FtpTestCard> createState() => _FtpTestCardState();
}

class _FtpTestCardState extends State<FtpTestCard> {
  late final result = ftpTestResultOf(widget.player);

  /// FTP vor dem Übernehmen, für „Rückgängig“. Null solange nicht übernommen.
  int? _previous;

  void _accept(int ftp) {
    setState(() => _previous = widget.app.ftp.value);
    widget.app.ftp.value = ftp;
    _markAccepted(true);
  }

  void _undo() {
    final prev = _previous;
    if (prev == null) return;
    widget.app.ftp.value = prev;
    _markAccepted(false);
    setState(() => _previous = null);
  }

  /// Merkt im Verlaufseintrag dieser Fahrt, ob die Test-FTP übernommen ist.
  void _markAccepted(bool accepted) {
    final ride = completedRideOf(widget.player);
    if (ride == null) return;
    final h = widget.app.history;
    h.value = TrainingHistory([
      for (final r in h.value.rides)
        if (r.workoutId == ride.workoutId &&
            r.date.toUtc() == ride.date.toUtc())
          r.copyWith(testFtpAccepted: accepted)
        else
          r,
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final r = result;
    if (r == null) return const SizedBox.shrink();
    final t = Theme.of(context).textTheme;
    final old = widget.player.ftp;
    final ftp = r.ftp;
    return Card(
      margin: const EdgeInsets.symmetric(vertical: KkSpace.l),
      child: Padding(
        padding: const EdgeInsets.all(KkSpace.l),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('FTP-Test ausgewertet', style: t.titleMedium),
            const SizedBox(height: KkSpace.s),
            if (ftp == null)
              Text(
                'Keine neue FTP: ${r.explanation}',
                style: t.bodyMedium?.copyWith(color: KkColors.inkMuted),
              )
            else ...[
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text('$ftp W', style: KkType.metricL),
                  const SizedBox(width: KkSpace.m),
                  Text(_change(old, ftp), style: KkType.label),
                ],
              ),
              const SizedBox(height: KkSpace.xs),
              Text(
                r.explanation,
                style: t.bodySmall?.copyWith(color: KkColors.inkMuted),
              ),
              const SizedBox(height: KkSpace.m),
              if (ftp == old)
                Text('Deine FTP bleibt bei $old W.', style: t.bodyMedium)
              else if (_previous == null)
                Wrap(
                  spacing: KkSpace.s,
                  runSpacing: KkSpace.s,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    FilledButton.icon(
                      onPressed: () => _accept(ftp),
                      icon: const Icon(Icons.check),
                      label: Text('Neue FTP $ftp W übernehmen'),
                    ),
                    Text(
                      'Sonst bleibt es bei $old W.',
                      style: t.bodySmall?.copyWith(color: KkColors.inkMuted),
                    ),
                  ],
                )
              else
                Wrap(
                  spacing: KkSpace.s,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    const Icon(Icons.check_circle, color: KkColors.success),
                    Text(
                      'Übernommen. Alle Workouts rechnen jetzt mit $ftp W.',
                      style: t.bodyMedium,
                    ),
                    TextButton(
                      onPressed: _undo,
                      child: Text('Rückgängig ($_previous W)'),
                    ),
                  ],
                ),
            ],
            _History(history: widget.app.history),
          ],
        ),
      ),
    );
  }
}

String _change(int old, int neu) {
  final d = neu - old;
  if (d == 0) return 'unverändert';
  final pct = old > 0 ? (d / old * 100).round() : 0;
  final sign = d > 0 ? '+' : '−';
  return 'bisher $old W, $sign${d.abs()} W ($sign${pct.abs()} %)';
}

/// Die letzten Testergebnisse, neueste zuerst.
class _History extends StatelessWidget {
  const _History({required this.history});
  final ValueNotifier<TrainingHistory> history;

  static const _shown = 8;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: history,
    builder: (context, h, _) {
      final tests = h.ftpTests.reversed.take(_shown).toList();
      if (tests.length < 2) return const SizedBox.shrink();
      final t = Theme.of(context).textTheme;
      return Padding(
        padding: const EdgeInsets.only(top: KkSpace.l),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Bisherige Tests', style: t.labelLarge),
            const SizedBox(height: KkSpace.xs),
            for (final r in tests)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  children: [
                    SizedBox(
                      width: 96,
                      child: Text(_date(r.date.toLocal()), style: t.bodySmall),
                    ),
                    SizedBox(
                      width: 72,
                      child: Text('${r.testFtp} W', style: KkType.label),
                    ),
                    if (r.testFtpAccepted)
                      Text(
                        'übernommen',
                        style: t.bodySmall?.copyWith(color: KkColors.success),
                      ),
                  ],
                ),
              ),
          ],
        ),
      );
    },
  );
}

String _date(DateTime d) => '${d.day}.${d.month}.${d.year}';
