import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../overlay/overlay_window.dart';
import 'coach/ride_feedback.dart';
import '../export/ride_export_dialog.dart';
import '../export/strava_exporter.dart';
import '../player/hud_mapping.dart';
import '../player/workout_player.dart';
import '../theme/tokens.dart';
import '../workouts/workout.dart';
import 'training/compact_hud.dart';
import 'training/hud_data.dart';
import 'training/training_hud.dart';

/// The ride: the training overlay on the screen edges, a slim control bar
/// at the top centre, and a summary with export when the ride ends.
///
/// Keys: Space = Pause/Weiter, ↑/↓ = Intensität ±1 %, → = Intervall
/// überspringen, O = Overlay-Modus (kleines Fenster immer im Vordergrund).
class RideScreen extends StatefulWidget {
  const RideScreen({
    super.key,
    required this.app,
    required this.workout,
    required this.ftp,
  });

  final AppState app;
  final Workout workout;
  final int ftp;

  @override
  State<RideScreen> createState() => _RideScreenState();
}

class _RideScreenState extends State<RideScreen> {
  late final WorkoutPlayer player;
  late final List<HudSegment> segments;

  @override
  void initState() {
    super.initState();
    final devices = widget.app.devices;
    segments = hudSegmentsOf(widget.workout);
    player = WorkoutPlayer(
      workout: widget.workout,
      ftp: widget.ftp,
      trainer: devices,
      readMetrics: () => (
        power: devices.metrics.power,
        cadence: devices.metrics.cadence,
        heartRate: devices.metrics.heartRate,
        speed: devices.metrics.speed,
      ),
    )..armAutoStart();
  }

  @override
  void dispose() {
    widget.app.overlay.exit();
    if (player.state != PlayerState.finished) player.finish();
    player.dispose();
    super.dispose();
  }

  Future<void> _confirmFinish() async {
    if (player.state == PlayerState.ready) {
      Navigator.of(context).pop();
      return;
    }
    final quit = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Workout beenden?'),
        content: const Text('Deine bisherige Fahrt wird zusammengefasst.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Weiterfahren'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Beenden'),
          ),
        ],
      ),
    );
    if (quit == true) {
      await widget.app.overlay.exit();
      player.finish();
    }
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent || player.state == PlayerState.finished) {
      return KeyEventResult.ignored;
    }
    switch (e.logicalKey) {
      case LogicalKeyboardKey.space:
        player.togglePause();
      case LogicalKeyboardKey.arrowUp:
        player.adjustIntensity(1);
      case LogicalKeyboardKey.arrowDown:
        player.adjustIntensity(-1);
      case LogicalKeyboardKey.arrowRight:
        if (player.state != PlayerState.ready) player.skipSegment();
      case LogicalKeyboardKey.keyO:
        widget.app.overlay.toggle();
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop:
          player.state == PlayerState.ready ||
          player.state == PlayerState.finished,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmFinish();
      },
      child: ListenableBuilder(
        listenable: Listenable.merge([
          player,
          widget.app.devices,
          widget.app.overlay,
        ]),
        builder: (context, _) {
          final overlay = widget.app.overlay;
          if (player.state == PlayerState.finished) {
            // A natural end also leaves overlay mode, so the summary is big.
            if (overlay.active) overlay.exit();
            return Scaffold(
              appBar: AppBar(title: Text(widget.workout.name)),
              body: _Summary(app: widget.app, player: player),
            );
          }
          final m = widget.app.devices.metrics;
          final hud = hudDataOf(
            player,
            segments,
            power: m.power,
            heartRate: m.heartRate,
            cadence: m.cadence,
          );
          if (overlay.active) {
            return Scaffold(
              body: Focus(
                autofocus: true,
                onKeyEvent: _onKey,
                child: OverlayDragArea(
                  window: overlay.window,
                  child: CompactHud(
                    data: hud,
                    controls: _CompactControls(
                      player: player,
                      overlay: overlay,
                    ),
                  ),
                ),
              ),
            );
          }
          return Scaffold(
            body: Focus(
              autofocus: true,
              onKeyEvent: _onKey,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  TrainingHud(data: hud),
                  Positioned(
                    top: KkSpace.l,
                    left: 0,
                    right: 0,
                    child: Center(
                      child: _ControlBar(
                        player: player,
                        overlay: overlay,
                        onFinish: _confirmFinish,
                      ),
                    ),
                  ),
                  if (player.state == PlayerState.ready)
                    Center(child: _StartCard(player: player)),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _ControlBar extends StatelessWidget {
  const _ControlBar({
    required this.player,
    required this.overlay,
    required this.onFinish,
  });
  final WorkoutPlayer player;
  final OverlayController overlay;
  final VoidCallback onFinish;

  @override
  Widget build(BuildContext context) {
    final running = player.state == PlayerState.running;
    final started = player.state != PlayerState.ready;
    final pct = (player.intensity * 100).round();
    return HudPanel(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: running ? 'Pause (Leertaste)' : 'Weiter (Leertaste)',
            onPressed: started ? player.togglePause : null,
            icon: Icon(running ? Icons.pause : Icons.play_arrow),
          ),
          IconButton(
            tooltip: 'Intervall überspringen (→)',
            onPressed: started ? player.skipSegment : null,
            icon: const Icon(Icons.skip_next),
          ),
          const SizedBox(width: KkSpace.s),
          IconButton(
            tooltip: 'Intensität −1 % (↓)',
            onPressed: () => player.adjustIntensity(-1),
            icon: const Icon(Icons.remove),
          ),
          Text(
            '$pct %',
            style: KkType.label.copyWith(
              color: pct == 100 ? KkColors.ink : KkColors.accent,
            ),
          ),
          IconButton(
            tooltip: 'Intensität +1 % (↑)',
            onPressed: () => player.adjustIntensity(1),
            icon: const Icon(Icons.add),
          ),
          const SizedBox(width: KkSpace.s),
          if (overlay.supported)
            IconButton(
              tooltip: 'Overlay-Modus: kleines Fenster über deinem Video (O)',
              onPressed: overlay.enter,
              icon: const Icon(Icons.picture_in_picture_alt),
            ),
          IconButton(
            tooltip: 'Workout beenden',
            onPressed: onFinish,
            icon: const Icon(Icons.stop),
          ),
        ],
      ),
    );
  }
}

/// Small buttons inside the compact overlay.
class _CompactControls extends StatelessWidget {
  const _CompactControls({required this.player, required this.overlay});
  final WorkoutPlayer player;
  final OverlayController overlay;

  @override
  Widget build(BuildContext context) {
    final running = player.state == PlayerState.running;
    const dense = VisualDensity.compact;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          visualDensity: dense,
          tooltip: 'Durchsichtiger',
          onPressed: () => overlay.adjustOpacity(-5),
          icon: const Icon(Icons.remove, size: 18),
        ),
        Text('${(overlay.opacity * 100).round()} %', style: KkType.label),
        IconButton(
          visualDensity: dense,
          tooltip: 'Deckender',
          onPressed: () => overlay.adjustOpacity(5),
          icon: const Icon(Icons.add, size: 18),
        ),
        IconButton(
          visualDensity: dense,
          tooltip: running ? 'Pause' : 'Weiter',
          onPressed: player.state == PlayerState.ready
              ? player.start
              : player.togglePause,
          icon: Icon(running ? Icons.pause : Icons.play_arrow, size: 20),
        ),
        IconButton(
          visualDensity: dense,
          tooltip: 'Großes Fenster (O)',
          onPressed: overlay.exit,
          icon: const Icon(Icons.open_in_full, size: 18),
        ),
      ],
    );
  }
}

class _StartCard extends StatelessWidget {
  const _StartCard({required this.player});
  final WorkoutPlayer player;

  @override
  Widget build(BuildContext context) {
    final noTrainer = !player.trainer.trainerReady;
    return HudPanel(
      child: Padding(
        padding: const EdgeInsets.all(KkSpace.l),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(player.workout.name, style: KkType.title),
            const SizedBox(height: KkSpace.s),
            Text('FTP ${player.ftp} W', style: KkType.body),
            if (noTrainer) ...[
              const SizedBox(height: KkSpace.s),
              Text(
                'Kein Trainer verbunden: die Leistung wird nicht gesteuert.',
                style: KkType.body.copyWith(color: KkColors.inkMuted),
              ),
            ],
            const SizedBox(height: KkSpace.l),
            FilledButton.icon(
              autofocus: true,
              onPressed: player.start,
              icon: const Icon(Icons.play_arrow),
              label: const Text('Start'),
            ),
            if (player.autoStart) ...[
              const SizedBox(height: KkSpace.s),
              Text(
                'oder einfach lostreten',
                style: KkType.body.copyWith(color: KkColors.inkMuted),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary({required this.app, required this.player});
  final AppState app;
  final WorkoutPlayer player;

  Future<void> _export(BuildContext context) async {
    final ride = player.recording;
    if (ride == null) return;
    // One local profile until profiles arrive in step 3.
    final exporter = await StravaExporter.forProfile('default');
    if (!context.mounted) return;
    await showRideExportDialog(context, ride: ride, exporter: exporter);
  }

  @override
  Widget build(BuildContext context) {
    final summary = player.summary;
    String v(int? x, String unit) => x == null ? '–' : '$x $unit'.trim();
    final rows = [
      ('Dauer', formatClock(Duration(seconds: summary.durationSec))),
      ('Ø Leistung', v(summary.avgPower, 'W')),
      ('Normalized Power', v(summary.normalizedPower, 'W')),
      ('TSS', v(summary.tss, '')),
      ('Ø Puls', v(summary.avgHeartRate, 'bpm')),
      ('Max. Puls', v(summary.maxHeartRate, 'bpm')),
      ('Ø Trittfrequenz', v(summary.avgCadence, 'rpm')),
    ];
    return ListView(
      padding: const EdgeInsets.all(KkSpace.xl),
      children: [
        Text('Geschafft!', style: KkType.title),
        const SizedBox(height: KkSpace.l),
        for (final (label, value) in rows)
          ListTile(
            title: Text(label),
            trailing: Text(value, style: KkType.metricM),
          ),
        RideFeedback(app: app, player: player),
        if (player.recording != null && player.recording!.samples.isNotEmpty)
          FilledButton.icon(
            onPressed: () => _export(context),
            icon: const Icon(Icons.upload),
            label: const Text('Als FIT speichern / zu Strava hochladen'),
          ),
        const SizedBox(height: KkSpace.s),
        OutlinedButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Zurück zur Übersicht'),
        ),
      ],
    );
  }
}
