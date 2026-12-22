import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../coach/history.dart';
import '../routes/route_profile.dart' show routeWorkoutPrefix;
import '../theme/tokens.dart';
import '../workouts/workout.dart';
import '../workouts/workout_library.dart';
import 'workout_detail_screen.dart';

/// Trainingsverlauf: Fitness, Ermüdung und Form, Wochenbelastung und alle
/// in Kellerkind gefahrenen Einheiten, neueste zuerst.
class HistoryScreen extends StatelessWidget {
  const HistoryScreen({
    super.key,
    required this.app,
    this.clock = DateTime.now,
  });

  final AppState app;
  final DateTime Function() clock;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Trainingsverlauf')),
      body: FutureBuilder<WorkoutLibrary>(
        future: app.library,
        builder: (context, lib) => ValueListenableBuilder(
          valueListenable: app.history,
          builder: (context, history, _) => _Body(
            app: app,
            history: history,
            library: lib.data,
            today: clock(),
          ),
        ),
      ),
    );
  }
}

class _Body extends StatelessWidget {
  const _Body({
    required this.app,
    required this.history,
    required this.library,
    required this.today,
  });

  final AppState app;
  final TrainingHistory history;
  final WorkoutLibrary? library;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final rides = history.rides.reversed.toList();
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 820),
        child: ListView(
          padding: const EdgeInsets.all(KkSpace.xl),
          children: [
            if (rides.isEmpty)
              const _Panel(
                child: Text(
                  'Noch keine Trainings im Verlauf. Nach jeder Fahrt ab '
                  '5 Minuten landet sie hier, zusammen mit deiner Einschätzung, '
                  'wie sie sich angefühlt hat.',
                  style: KkType.body,
                ),
              )
            else ...[
              _Section(
                label: 'Stand heute',
                child: _LoadTiles(history: history, today: today),
              ),
              _Section(
                label: 'Belastung je Woche (TSS)',
                child: _WeekBars(weeks: weeklyLoad(history, today)),
              ),
              for (final month in groupByMonth(rides))
                _Section(
                  label: month.title,
                  child: Column(
                    children: [
                      for (final (i, r) in month.rides.indexed) ...[
                        if (i > 0)
                          const Divider(height: 1, color: KkColors.line),
                        _RideTile(
                          ride: r,
                          workout: r.workoutId == null
                              ? null
                              : app.customWorkouts.byId(r.workoutId!) ??
                                    library?.byId(r.workoutId!),
                          onOpen: (w) => Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                              builder: (_) =>
                                  WorkoutDetailScreen(app: app, workout: w),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ Daten

/// Summen einer Kalenderwoche (Montag bis Sonntag).
class WeekLoad {
  const WeekLoad(this.monday, this.tss, this.durationSec, this.count);
  final DateTime monday;
  final double tss;
  final int durationSec;
  final int count;
}

DateTime _mondayOf(DateTime d) =>
    DateTime(d.year, d.month, d.day).subtract(Duration(days: d.weekday - 1));

/// Die letzten [weeks] Wochen bis einschließlich der von [today], älteste zuerst.
List<WeekLoad> weeklyLoad(
  TrainingHistory history,
  DateTime today, {
  int weeks = 12,
}) {
  final current = _mondayOf(today);
  final mondays = [
    for (var i = weeks - 1; i >= 0; i--)
      DateTime(current.year, current.month, current.day - 7 * i),
  ];
  return [
    for (final m in mondays)
      () {
        final inWeek = history.rides.where((r) {
          final local = r.date.toLocal();
          return _mondayOf(local) == m;
        });
        return WeekLoad(
          m,
          inWeek.fold(0.0, (s, r) => s + r.tss),
          inWeek.fold(0, (s, r) => s + r.durationSec),
          inWeek.length,
        );
      }(),
  ];
}

const _months = [
  'Januar',
  'Februar',
  'März',
  'April',
  'Mai',
  'Juni',
  'Juli',
  'August',
  'September',
  'Oktober',
  'November',
  'Dezember',
];
const _weekdays = ['Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa', 'So'];

class MonthGroup {
  const MonthGroup(this.title, this.rides);
  final String title;
  final List<CompletedRide> rides;
}

/// Gruppiert Fahrten (in der gegebenen Reihenfolge) nach Kalendermonat.
List<MonthGroup> groupByMonth(List<CompletedRide> rides) {
  final groups = <MonthGroup>[];
  String? key;
  for (final r in rides) {
    final d = r.date.toLocal();
    final title = '${_months[d.month - 1]} ${d.year}';
    if (title != key) {
      groups.add(MonthGroup(title, []));
      key = title;
    }
    groups.last.rides.add(r);
  }
  return groups;
}

/// „Mi 16.12. · 18:05“
String formatRideDate(DateTime date) {
  final d = date.toLocal();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${_weekdays[d.weekday - 1]} ${two(d.day)}.${two(d.month)}. · '
      '${two(d.hour)}:${two(d.minute)}';
}

/// „1:04 h“ oder „45 min“
String formatRideDuration(int sec) {
  final m = (sec / 60).round();
  if (m < 60) return '$m min';
  return '${m ~/ 60}:${(m % 60).toString().padLeft(2, '0')} h';
}

/// Farbe der Kategorie, passend zu den Leistungszonen.
Color categoryColor(WorkoutCategory c) => switch (c) {
  WorkoutCategory.recovery => PowerZone.z1.color,
  WorkoutCategory.endurance => PowerZone.z2.color,
  WorkoutCategory.tempo => PowerZone.z3.color,
  WorkoutCategory.sweetspot ||
  WorkoutCategory.threshold ||
  WorkoutCategory.overunder => PowerZone.z4.color,
  WorkoutCategory.vo2max || WorkoutCategory.test => PowerZone.z5.color,
  WorkoutCategory.anaerobic => PowerZone.z6.color,
  WorkoutCategory.sprint => PowerZone.z7.color,
};

// ------------------------------------------------------------------ Layout

class _Section extends StatelessWidget {
  const _Section({required this.label, required this.child});
  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: KkSpace.xl),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(label.toUpperCase(), style: KkType.label),
        const SizedBox(height: KkSpace.s),
        _Panel(child: child),
      ],
    ),
  );
}

class _Panel extends StatelessWidget {
  const _Panel({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: KkColors.surface,
      border: Border.all(color: KkColors.line),
    ),
    child: Padding(padding: const EdgeInsets.all(KkSpace.l), child: child),
  );
}

class _LoadTiles extends StatelessWidget {
  const _LoadTiles({required this.history, required this.today});
  final TrainingHistory history;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    // Morgen früh = inklusive der heutigen Fahrten.
    final load = history.loadOn(
      DateTime(today.year, today.month, today.day + 1),
    );
    final week = weeklyLoad(history, today, weeks: 1).single;
    final form = load.form;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: _Tile(
            label: 'Fitness',
            value: load.fitness.toStringAsFixed(0),
            hint: 'Schnitt 42 Tage',
          ),
        ),
        Expanded(
          child: _Tile(
            label: 'Ermüdung',
            value: load.fatigue.toStringAsFixed(0),
            hint: 'Schnitt 7 Tage',
          ),
        ),
        Expanded(
          child: _Tile(
            label: 'Form',
            value: '${form > 0 ? '+' : ''}${form.toStringAsFixed(0)}',
            hint: form < -20
                ? 'Stark belastet'
                : form < -5
                ? 'Im Aufbau'
                : form <= 10
                ? 'Ausgeglichen'
                : 'Erholt',
            color: form < -20 ? KkColors.danger : null,
          ),
        ),
        Expanded(
          child: _Tile(
            label: 'Diese Woche',
            value: '${week.count}',
            hint:
                '${formatRideDuration(week.durationSec)} · '
                '${week.tss.toStringAsFixed(0)} TSS',
          ),
        ),
        Expanded(
          child: _Tile(
            label: 'Gesamt',
            value: '${history.rides.length}',
            hint: 'Trainings',
          ),
        ),
      ],
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.label,
    required this.value,
    required this.hint,
    this.color,
  });
  final String label;
  final String value;
  final String hint;
  final Color? color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: KkSpace.l),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label.toUpperCase(), style: KkType.label),
        const SizedBox(height: KkSpace.xs),
        Text(value, style: KkType.metricM.copyWith(color: color)),
        Text(hint, style: KkType.body.copyWith(color: KkColors.inkMuted)),
      ],
    ),
  );
}

class _WeekBars extends StatelessWidget {
  const _WeekBars({required this.weeks});
  final List<WeekLoad> weeks;

  @override
  Widget build(BuildContext context) {
    final max = weeks.fold(0.0, (m, w) => w.tss > m ? w.tss : m);
    const barArea = 96.0;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (final (i, w) in weeks.indexed)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    w.tss > 0 ? w.tss.toStringAsFixed(0) : '',
                    style: KkType.label.copyWith(letterSpacing: 0),
                  ),
                  const SizedBox(height: KkSpace.xs),
                  Container(
                    height: max == 0 ? 0 : barArea * w.tss / max,
                    color: i == weeks.length - 1
                        ? KkColors.accent
                        : KkColors.ink,
                  ),
                  Container(height: KkLine.hair, color: KkColors.line),
                  const SizedBox(height: KkSpace.xs),
                  Text(
                    '${w.monday.day}.${w.monday.month}.',
                    style: KkType.label.copyWith(
                      letterSpacing: 0,
                      color: KkColors.inkFaint,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _RideTile extends StatelessWidget {
  const _RideTile({
    required this.ride,
    required this.workout,
    required this.onOpen,
  });

  final CompletedRide ride;
  final Workout? workout;
  final void Function(Workout) onOpen;

  @override
  Widget build(BuildContext context) {
    final r = ride;
    final w = workout;
    final feeling = r.feeling;
    final meta = [
      formatRideDuration(r.durationSec),
      '${r.tss.toStringAsFixed(0)} TSS',
      r.category.label,
      if (r.level != null) 'Stufe ${r.level!.toStringAsFixed(1)}',
    ].join(' · ');
    return InkWell(
      onTap: w == null ? null : () => onOpen(w),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: KkSpace.m),
        child: Row(
          children: [
            Container(
              width: KkLine.marker,
              height: 44,
              color: categoryColor(r.category),
            ),
            const SizedBox(width: KkSpace.m),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    formatRideDate(r.date),
                    style: KkType.label.copyWith(letterSpacing: 0.3),
                  ),
                  Text(
                    w?.name ??
                        (r.workoutId?.startsWith(routeWorkoutPrefix) ?? false
                            ? 'Strecke'
                            : r.category.label),
                    style: KkType.body.copyWith(fontWeight: FontWeight.w600),
                  ),
                  Text(
                    meta,
                    style: KkType.body.copyWith(color: KkColors.inkMuted),
                  ),
                ],
              ),
            ),
            if (feeling != null || r.rpe != null)
              Text(
                feeling == RideFeeling.failed || r.rpe == null
                    ? feeling!.label
                    : 'RPE ${r.rpe}',
                style: KkType.body.copyWith(
                  fontWeight: FontWeight.w600,
                  color: feeling == RideFeeling.failed
                      ? KkColors.danger
                      : KkColors.inkMuted,
                ),
              ),
            if (w != null) ...[
              const SizedBox(width: KkSpace.s),
              const Icon(Icons.chevron_right, color: KkColors.inkFaint),
            ],
          ],
        ),
      ),
    );
  }
}
