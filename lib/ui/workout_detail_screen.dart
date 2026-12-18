import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../ble/device_manager.dart';
import '../workouts/workout.dart';
import 'devices_screen.dart';
import 'ride_screen.dart';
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

  @override
  Widget build(BuildContext context) {
    final w = workout;
    final t = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: Text(w.name)),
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
