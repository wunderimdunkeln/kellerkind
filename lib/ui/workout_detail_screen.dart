import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../ble/device_manager.dart';
import '../builder/workout_draft.dart';
import '../workouts/workout.dart';
import 'builder/workout_builder_screen.dart';
import 'devices_screen.dart';
import 'ride_screen.dart';
import 'routes/routes_screen.dart';
import '../player/hud_mapping.dart';
import '../theme/tokens.dart';
import 'training/workout_profile.dart';

class WorkoutDetailScreen extends StatelessWidget {
  const WorkoutDetailScreen({
    super.key,
    required this.app,
    required this.workout,
  });

  final AppState app;
  final Workout workout;

  Future<void> _copy(BuildContext context, Workout w) async {
    final copy = await WorkoutBuilderScreen.copy(context, app, w);
    if (copy == null || !context.mounted) return;
    Navigator.pushReplacement(
      context,
      MaterialPageRoute<void>(
        builder: (_) => WorkoutDetailScreen(app: app, workout: copy),
      ),
    );
  }

  Future<void> _delete(BuildContext context, Workout w) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Workout löschen?'),
        content: Text(
          '„${w.name}“ wird gelöscht. Gefahrene Einheiten bleiben im '
          'Trainingsverlauf.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Löschen'),
          ),
        ],
      ),
    );
    if (yes != true || !context.mounted) return;
    try {
      await app.customWorkouts.delete(w.id);
    } on Object catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Workout konnte nicht gelöscht werden: $e')),
      );
      return;
    }
    if (context.mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: app.customWorkouts,
    // Nach dem Bearbeiten gleich der neue Stand.
    builder: (context, _) =>
        _page(context, app.customWorkouts.byId(workout.id) ?? workout),
  );

  Widget _page(BuildContext context, Workout w) {
    final t = Theme.of(context).textTheme;
    final WorkoutDraft? draft = app.customWorkouts.draftOf(w.id);
    return Scaffold(
      appBar: AppBar(
        title: Text(w.name),
        actions: [
          if (draft != null)
            TextButton.icon(
              icon: const Icon(Icons.edit_outlined),
              label: const Text('Bearbeiten'),
              onPressed: () => WorkoutBuilderScreen.edit(context, app, draft),
            ),
          TextButton.icon(
            icon: const Icon(Icons.copy),
            label: Text(draft != null ? 'Kopieren' : 'Kopie bearbeiten'),
            onPressed: () => _copy(context, w),
          ),
          if (draft != null)
            IconButton(
              tooltip: 'Workout löschen',
              icon: const Icon(Icons.delete_outline),
              onPressed: () => _delete(context, w),
            ),
          const SizedBox(width: 8),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Wrap(
            spacing: 8,
            children: [
              Chip(label: Text(w.category.label)),
              Chip(label: Text(formatClock(Duration(seconds: w.durationSec)))),
              if (w.tss != null) Chip(label: Text('TSS ${w.tss}')),
              if (w.intensityFactor != null)
                Chip(
                  label: Text('IF ${w.intensityFactor!.toStringAsFixed(2)}'),
                ),
            ],
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 160,
            child: WorkoutProfile(segments: hudSegmentsOf(w)),
          ),
          const SizedBox(height: 16),
          Text(w.description, style: t.bodyLarge),
          const SizedBox(height: 24),
          ListenableBuilder(
            listenable: app.devices,
            builder: (context, _) {
              final ready = app.devices.trainerState == LinkState.connected;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!ready)
                    Card(
                      child: ListTile(
                        leading: const Icon(Icons.info_outline),
                        title: const Text('Kein Smarttrainer verbunden'),
                        subtitle: const Text(
                          'Du kannst trotzdem starten, die Leistung wird dann '
                          'nicht gesteuert.',
                        ),
                        trailing: TextButton(
                          onPressed: () => Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                              builder: (_) =>
                                  DevicesScreen(manager: app.devices),
                            ),
                          ),
                          child: const Text('Verbinden'),
                        ),
                      ),
                    ),
                  const SizedBox(height: 8),
                  ValueListenableBuilder(
                    valueListenable: app.ftp,
                    builder: (context, ftp, _) => FilledButton.icon(
                      icon: const Icon(Icons.play_arrow),
                      label: Text('Workout starten (FTP $ftp W)'),
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) =>
                              RideScreen(app: app, workout: w, ftp: ftp),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.terrain),
                    label: const Text('Auf einer Strecke fahren'),
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => RoutesScreen(app: app, workout: w),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 24),
          Text(
            'Quelle: ${w.source.name}'
            '${w.source.license.isNotEmpty ? ' (${w.source.license})' : ''}',
            style: t.bodySmall,
          ),
        ],
      ),
    );
  }
}
