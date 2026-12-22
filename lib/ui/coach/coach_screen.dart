import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../../app_state.dart';
import '../../coach/coach.dart';
import '../../coach/coach_store.dart';
import '../../coach/goals.dart';
import '../../coach/history.dart';
import '../../coach/strava_history.dart';
import '../../export/strava/strava_client.dart';
import '../../export/strava_exporter.dart';
import '../../player/hud_mapping.dart';
import '../../theme/tokens.dart';
import '../../workouts/workout.dart';
import '../library_screen.dart';
import '../main_actions.dart';
import '../routes/routes_screen.dart';
import '../training/workout_profile.dart';
import '../workout_detail_screen.dart';

/// Tagesvorschlag: Ziel, Zeit, Erholung und Schlaf eingeben, Vorschlag aus
/// eigenem Verlauf und Strava bekommen.
class CoachScreen extends StatefulWidget {
  const CoachScreen({
    super.key,
    required this.app,
    this.history,
    this.storeFile,
    this.stravaFactory,
    this.clock = DateTime.now,
    this.isHome = false,
  });

  final AppState app;

  /// In Kellerkind gefahrene Einheiten (aus dem Profil), falls vorhanden.
  final ValueListenable<TrainingHistory>? history;

  /// Wo Ziel, Zeit und Strava-Aktivitäten liegen. Standard:
  /// `coach.json` im App-Datenordner. Tests geben eine eigene Datei an.
  final Future<File?> Function()? storeFile;

  /// Liefert die Strava-Anbindung. Null in Tests ohne Strava.
  final Future<StravaExporter?> Function()? stravaFactory;
  final DateTime Function() clock;

  /// Als Startseite: zeigt FTP, Bibliothek-Button und die Hauptnavigation
  /// in der Titelleiste.
  final bool isHome;

  @override
  State<CoachScreen> createState() => _CoachScreenState();
}

class _CoachScreenState extends State<CoachScreen> {
  CoachStore _store = CoachStore();
  File? _file;
  Coach? _coach;
  StravaExporter? _strava;
  bool _syncing = false;
  String? _stravaError;

  RecoveryState _recovery = RecoveryState.normal;
  SleepQuality _sleep = SleepQuality.okay;
  WorkoutCategory? _category;

  static const _minuteChoices = [30, 45, 60, 75, 90, 120];

  @override
  void initState() {
    super.initState();
    widget.history?.addListener(_changed);
    widget.app.ftp.addListener(_changed);
    widget.app.customWorkouts.addListener(_changed);
    _init();
  }

  @override
  void dispose() {
    widget.history?.removeListener(_changed);
    widget.app.ftp.removeListener(_changed);
    widget.app.customWorkouts.removeListener(_changed);
    _strava?.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _init() async {
    final lib = await widget.app.library;
    final coach = Coach(lib.workouts);
    if (!mounted) return;
    setState(() => _coach = coach);

    try {
      final file = await (widget.storeFile ?? _defaultFile)();
      if (file != null) {
        final store = await CoachStore.load(file);
        if (!mounted) return;
        setState(() {
          _file = file;
          _store = store;
        });
      }
    } on Object {
      // Ohne Speicher geht es auch, nur ohne Erinnerung.
    }

    try {
      final strava = await (widget.stravaFactory ?? _defaultStrava)();
      if (!mounted || strava == null) return;
      strava.addListener(_changed);
      setState(() => _strava = strava);
    } on Object {
      // Strava ist optional.
    }
  }

  static Future<File?> _defaultFile() async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}${Platform.pathSeparator}coach.json');
  }

  static Future<StravaExporter?> _defaultStrava() =>
      StravaExporter.forProfile('default');

  Future<void> _save() async {
    final f = _file;
    if (f != null) await _store.save(f);
  }

  Future<void> _syncStrava() async {
    final strava = _strava;
    if (strava == null) return;
    setState(() {
      _syncing = true;
      _stravaError = null;
    });
    try {
      if (!strava.isConnected) await strava.connect();
      if (!strava.isConnected) return;
      final now = widget.clock();
      final raw = await strava.client.listActivities(
        after: _store.syncFrom(now),
      );
      _store.mergeActivities(raw.map(StravaActivity.fromApi), now);
      await _save();
      await widget.app.refreshSpeedProfile();
    } on StravaException catch (e) {
      _stravaError = e.message;
    } on Object catch (e) {
      _stravaError = 'Strava-Verlauf konnte nicht geladen werden: $e';
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  CoachPlan? _plan() {
    final coach = _coach;
    if (coach == null) return null;
    final own = widget.history?.value ?? TrainingHistory(const []);
    final strava = stravaRides(_store.activities, ftp: widget.app.ftp.value);
    return coach.suggest(
      SessionRequest(
        availableMinutes: _store.minutes,
        recovery: _recovery,
        sleep: _sleep,
        goal: _store.goal,
        date: widget.clock(),
        category: _category,
      ),
      combineWithStrava(own, strava),
      saved: widget.app.customWorkouts.generated,
    );
  }

  @override
  Widget build(BuildContext context) {
    final plan = _plan();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Trainingsvorschlag'),
        actions: widget.isHome
            ? [
                FtpChip(app: widget.app),
                const SizedBox(width: 8),
                TextButton.icon(
                  icon: const Icon(Icons.list),
                  label: const Text('Workoutbibliothek'),
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => LibraryScreen(app: widget.app),
                    ),
                  ),
                ),
                TextButton.icon(
                  icon: const Icon(Icons.terrain),
                  label: const Text('Strecken'),
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => RoutesScreen(app: widget.app),
                    ),
                  ),
                ),
                ...mainNavActions(context, widget.app),
                const SizedBox(width: 8),
              ]
            : null,
      ),
      body: LayoutBuilder(
        builder: (context, box) {
          final inputs = _Inputs(
            goal: _store.goal,
            minutes: _store.minutes,
            minuteChoices: _minuteChoices,
            recovery: _recovery,
            sleep: _sleep,
            category: _category,
            onGoal: (g) => setState(() {
              _store.goal = g;
              _save();
            }),
            onMinutes: (m) => setState(() {
              _store.minutes = m;
              _save();
            }),
            onRecovery: (r) => setState(() => _recovery = r),
            onSleep: (s) => setState(() => _sleep = s),
            onCategory: (c) => setState(() => _category = c),
          );
          final strava = _StravaCard(
            strava: _strava,
            store: _store,
            syncing: _syncing,
            error: _stravaError,
            ownRides: widget.history?.value.rides.length,
            onSync: _syncStrava,
          );
          final result = plan == null
              ? const Padding(
                  padding: EdgeInsets.all(KkSpace.xxl),
                  child: Center(child: CircularProgressIndicator()),
                )
              : _PlanView(plan: plan, app: widget.app);
          if (box.maxWidth >= 900) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 380,
                  child: ListView(
                    padding: const EdgeInsets.all(KkSpace.l),
                    children: [
                      inputs,
                      const SizedBox(height: KkSpace.l),
                      strava,
                    ],
                  ),
                ),
                const VerticalDivider(width: 1),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.all(KkSpace.l),
                    children: [result],
                  ),
                ),
              ],
            );
          }
          return ListView(
            padding: const EdgeInsets.all(KkSpace.l),
            children: [
              inputs,
              const SizedBox(height: KkSpace.l),
              strava,
              const SizedBox(height: KkSpace.l),
              result,
            ],
          );
        },
      ),
    );
  }
}

class _Inputs extends StatelessWidget {
  const _Inputs({
    required this.goal,
    required this.minutes,
    required this.minuteChoices,
    required this.recovery,
    required this.sleep,
    required this.category,
    required this.onGoal,
    required this.onMinutes,
    required this.onRecovery,
    required this.onSleep,
    required this.onCategory,
  });

  final TrainingGoal goal;
  final int minutes;
  final List<int> minuteChoices;
  final RecoveryState recovery;
  final SleepQuality sleep;
  final WorkoutCategory? category;
  final ValueChanged<TrainingGoal> onGoal;
  final ValueChanged<int> onMinutes;
  final ValueChanged<RecoveryState> onRecovery;
  final ValueChanged<SleepQuality> onSleep;
  final ValueChanged<WorkoutCategory?> onCategory;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    Widget label(String s) => Padding(
      padding: const EdgeInsets.only(top: KkSpace.l, bottom: KkSpace.s),
      child: Text(s, style: t.labelLarge),
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(KkSpace.l),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Heute', style: t.titleMedium),
            label('Ziel'),
            DropdownButton<TrainingGoal>(
              key: const Key('coach-goal'),
              isExpanded: true,
              value: goal,
              items: [
                for (final g in TrainingGoal.values)
                  DropdownMenuItem(value: g, child: Text(g.label)),
              ],
              onChanged: (g) => g == null ? null : onGoal(g),
            ),
            Text(goal.description, style: t.bodySmall),
            label('Zeit'),
            Wrap(
              spacing: KkSpace.s,
              runSpacing: KkSpace.s,
              children: [
                for (final m in minuteChoices)
                  ChoiceChip(
                    label: Text('$m min'),
                    selected: minutes == m,
                    onSelected: (_) => onMinutes(m),
                  ),
              ],
            ),
            label('Wie erholt fühlst du dich?'),
            Wrap(
              spacing: KkSpace.s,
              runSpacing: KkSpace.s,
              children: [
                for (final r in RecoveryState.values)
                  ChoiceChip(
                    label: Text(r.label),
                    selected: recovery == r,
                    onSelected: (_) => onRecovery(r),
                  ),
              ],
            ),
            label('Wie hast du geschlafen?'),
            Wrap(
              spacing: KkSpace.s,
              runSpacing: KkSpace.s,
              children: [
                for (final s in SleepQuality.values)
                  ChoiceChip(
                    label: Text(s.label),
                    selected: sleep == s,
                    onSelected: (_) => onSleep(s),
                  ),
              ],
            ),
            // Hint as text below instead of a hover tooltip, which covered
            // the next label.
            Padding(
              padding: const EdgeInsets.only(top: KkSpace.xs),
              child: Text(sleep.hint, style: t.bodySmall),
            ),
            label('Trainingsart'),
            DropdownButton<WorkoutCategory?>(
              isExpanded: true,
              value: category,
              items: [
                const DropdownMenuItem(
                  value: null,
                  child: Text('Automatisch wählen'),
                ),
                for (final c in WorkoutCategory.values.where(
                  (c) => c != WorkoutCategory.test,
                ))
                  DropdownMenuItem(value: c, child: Text(c.label)),
              ],
              onChanged: onCategory,
            ),
          ],
        ),
      ),
    );
  }
}

class _StravaCard extends StatelessWidget {
  const _StravaCard({
    required this.strava,
    required this.store,
    required this.syncing,
    required this.error,
    required this.ownRides,
    required this.onSync,
  });

  final StravaExporter? strava;
  final CoachStore store;
  final bool syncing;
  final String? error;
  final int? ownRides;
  final VoidCallback onSync;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final s = strava;
    final last = store.lastStravaSync;
    final available = s != null && s.isAvailable;
    final rides = store.activities.where((a) => a.movingSec >= 600).length;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(KkSpace.l),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Trainingsverlauf', style: t.titleMedium),
            const SizedBox(height: KkSpace.s),
            Text(
              [
                if (ownRides != null) '$ownRides Einheiten in Kellerkind',
                '$rides Aktivitäten von Strava',
              ].join(' · '),
              style: t.bodyMedium,
            ),
            if (last != null)
              Text(
                'Zuletzt abgeglichen: ${_date(last.toLocal())}',
                style: t.bodySmall?.copyWith(color: KkColors.inkMuted),
              ),
            if (!available)
              Padding(
                padding: const EdgeInsets.only(top: KkSpace.s),
                child: Text(
                  'Strava ist in diesem Build nicht eingerichtet.',
                  style: t.bodySmall?.copyWith(color: KkColors.inkMuted),
                ),
              ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: KkSpace.s),
                child: Text(
                  error!,
                  style: t.bodySmall?.copyWith(color: KkColors.danger),
                ),
              ),
            const SizedBox(height: KkSpace.m),
            OutlinedButton.icon(
              onPressed: !available || syncing || s.busy ? null : onSync,
              icon: syncing
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.sync),
              label: Text(
                s != null && s.isConnected
                    ? 'Strava-Verlauf laden'
                    : 'Mit Strava verbinden und laden',
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _date(DateTime d) =>
    '${d.day}.${d.month}.${d.year}, ${d.hour}:${d.minute.toString().padLeft(2, '0')} Uhr';

String _num(double v) => v.toStringAsFixed(1).replaceAll('.', ',');

class _PlanView extends StatelessWidget {
  const _PlanView({required this.plan, required this.app});
  final CoachPlan plan;
  final AppState app;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final color = switch (plan.readiness) {
      Readiness.rest || Readiness.recover => KkColors.danger,
      Readiness.easy => KkColors.warning,
      Readiness.normal || Readiness.strong => KkColors.success,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          decoration: BoxDecoration(
            color: KkColors.surface,
            border: Border(
              left: BorderSide(color: color, width: KkLine.marker),
            ),
          ),
          padding: const EdgeInsets.all(KkSpace.l),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                plan.readiness.label,
                style: t.labelLarge?.copyWith(color: color),
              ),
              const SizedBox(height: KkSpace.xs),
              Text(plan.summary, style: t.titleLarge),
              if (plan.load.fitness > 0) ...[
                const SizedBox(height: KkSpace.s),
                Text(
                  'Fitness ${_num(plan.load.fitness)} · Ermüdung ${_num(plan.load.fatigue)} · '
                  'Form ${_num(plan.load.form)}',
                  style: t.bodySmall?.copyWith(color: KkColors.inkMuted),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: KkSpace.l),
        _SuggestionCard(s: plan.primary, app: app, primary: true),
        for (final (title, list) in [
          ('Für dich generiert', plan.alternatives.where((a) => a.generated)),
          ('Alternativen', plan.alternatives.where((a) => !a.generated)),
        ])
          if (list.isNotEmpty) ...[
            const SizedBox(height: KkSpace.xl),
            Text(title, style: t.titleMedium),
            const SizedBox(height: KkSpace.s),
            for (final a in list) ...[
              _SuggestionCard(s: a, app: app, primary: false),
              const SizedBox(height: KkSpace.s),
            ],
          ],
      ],
    );
  }
}

class _SuggestionCard extends StatelessWidget {
  const _SuggestionCard({
    required this.s,
    required this.app,
    required this.primary,
  });
  final Suggestion s;
  final AppState app;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final w = s.workout;
    void open() => Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => WorkoutDetailScreen(app: app, workout: w),
      ),
    );
    return Card(
      child: InkWell(
        onTap: open,
        child: Padding(
          padding: const EdgeInsets.all(KkSpace.l),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      w.name,
                      style: primary ? t.titleLarge : t.titleMedium,
                    ),
                  ),
                  if (primary)
                    FilledButton(
                      onPressed: open,
                      child: const Text('Ansehen und starten'),
                    ),
                ],
              ),
              const SizedBox(height: KkSpace.s),
              Wrap(
                spacing: KkSpace.s,
                runSpacing: KkSpace.xs,
                children: [
                  Chip(label: Text(s.kind.label)),
                  Chip(label: Text(w.category.label)),
                  Chip(label: Text('Stufe ${_num(s.level)}')),
                  Chip(
                    label: Text(formatClock(Duration(seconds: w.durationSec))),
                  ),
                  if (w.tss != null) Chip(label: Text('TSS ${w.tss}')),
                  Chip(
                    label: Text(
                      s.generated ? 'Neu generiert' : 'Aus der Bibliothek',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: KkSpace.m),
              SizedBox(
                height: primary ? 120 : 64,
                child: WorkoutProfile(segments: hudSegmentsOf(w)),
              ),
              const SizedBox(height: KkSpace.m),
              for (final r in primary ? s.reasons : s.reasons.take(2))
                Padding(
                  padding: const EdgeInsets.only(bottom: KkSpace.xs),
                  child: Text('· $r', style: t.bodyMedium),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
