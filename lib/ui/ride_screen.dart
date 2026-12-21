import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../overlay/overlay_window.dart';
import 'coach/ftp_test_card.dart';
import 'coach/ride_feedback.dart';
import '../export/ride_export_dialog.dart';
import '../export/strava_exporter.dart';
import '../player/hud_mapping.dart';
import '../player/trainer_target.dart';
import '../player/ramp_test_guard.dart';
import '../player/workout_player.dart';
import '../recovery/ride_checkpoint.dart';
import '../theme/tokens.dart';
import 'devices_screen.dart';
import '../workouts/workout.dart';
import 'training/compact_hud.dart';
import 'training/hud_data.dart';
import 'training/hud_layout.dart';
import 'training/training_hud.dart';

/// The ride: the training overlay tiles on the screen edges, a slim control
/// bar at the top centre, and a summary with export when the ride ends.
/// The rider can drag the tiles around and scale them; that is saved.
///
/// Keys: Space = Pause/Weiter, ↑/↓ = Intensität ±1 %, → = Intervall
/// überspringen, O = Overlay-Modus (ganzer Bildschirm, immer im
/// Vordergrund), K = kleines Overlay-Fenster mit allem in einer Kachel,
/// T = durchsichtiger Hintergrund im Overlay-Modus,
/// M = Ansicht Kacheln/Minimal.
class RideScreen extends StatefulWidget {
  const RideScreen({
    super.key,
    required this.app,
    required this.workout,
    required this.ftp,
    this.resume,
    this.saveOnly = false,
  });

  final AppState app;
  final Workout workout;
  final int ftp;

  /// An interrupted ride to continue (crash recovery).
  final RideCheckpoint? resume;

  /// With [resume]: end the ride at once and show the summary.
  final bool saveOnly;

  @override
  State<RideScreen> createState() => _RideScreenState();
}

class _RideScreenState extends State<RideScreen> {
  late final WorkoutPlayer player;
  late final RampTestGuard rampGuard;
  late final List<HudSegment> segments;
  RideCheckpointer? _checkpointer;

  @override
  void initState() {
    super.initState();
    final devices = widget.app.devices;
    segments = hudSegmentsOf(widget.workout);
    metrics() => (
      power: devices.metrics.power,
      cadence: devices.metrics.cadence,
      heartRate: devices.metrics.heartRate,
      speed: devices.metrics.speed,
    );
    player =
        widget.resume?.toPlayer(trainer: devices, readMetrics: metrics) ??
        WorkoutPlayer(
          workout: widget.workout,
          ftp: widget.ftp,
          trainer: devices,
          readMetrics: metrics,
        );
    // Speed and distance as on a flat road at the pedalled power, from the
    // rider's Strava profile (Markus 2026-12-21), not the trainer's value.
    player.recorder.speedProfile = widget.app.speedProfile.value;
    rampGuard = RampTestGuard(player);
    final store = widget.app.rides;
    if (store != null) _checkpointer = RideCheckpointer(player, store);
    if (widget.saveOnly) {
      player.finish();
    } else {
      player.armAutoStart();
    }
    widget.app.closeGuard.activate(_confirmClose);
  }

  @override
  void dispose() {
    widget.app.closeGuard.deactivate();
    widget.app.overlay.exit();
    if (player.state != PlayerState.finished) player.finish();
    _checkpointer?.dispose();
    rampGuard.dispose();
    player.dispose();
    super.dispose();
  }

  /// The window is about to close. Mid-ride the ride is saved first and
  /// can be continued at the next start.
  Future<bool> _confirmClose() async {
    final s = player.state;
    if (s == PlayerState.ready || s == PlayerState.finished) return true;
    await _checkpointer?.save();
    if (!mounted) return true;
    final close = await widget.app.overlay.whileCapturingAll(
      () => showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Kellerkind schließen?'),
          content: const Text(
            'Deine Fahrt ist zwischengespeichert. Beim nächsten Start kannst '
            'du weiterfahren oder sie speichern.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Schließen'),
            ),
            FilledButton(
              autofocus: true,
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Weiterfahren'),
            ),
          ],
        ),
      ),
    );
    if (close == true) await _checkpointer?.save();
    return close == true;
  }

  Future<void> _confirmFinish() async {
    if (player.state == PlayerState.ready) {
      Navigator.of(context).pop();
      return;
    }
    // In see-through overlay mode only the tiles take clicks; the dialog
    // sits in the middle, so the whole window has to take them meanwhile.
    final quit = await widget.app.overlay.whileCapturingAll(
      () => showDialog<bool>(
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
      ),
    );
    if (quit == true) {
      await widget.app.overlay.exit();
      player.finish();
    }
  }

  /// Devices screen on top of the ride, e.g. to connect the trainer by
  /// hand after it dropped. Overlay mode takes all clicks meanwhile.
  Future<void> _openDevices() => widget.app.overlay.whileCapturingAll(
    () => Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DevicesScreen(manager: widget.app.devices),
      ),
    ),
  );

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
      case LogicalKeyboardKey.keyK:
        final o = widget.app.overlay;
        o.compact ? o.exit() : o.enterCompact();
      case LogicalKeyboardKey.keyM:
        final hud = widget.app.settings.hud;
        hud.style = hud.style == HudStyle.tiles
            ? HudStyle.minimal
            : HudStyle.tiles;
      case LogicalKeyboardKey.keyT when widget.app.overlay.active:
        widget.app.overlay.setTransparent(
          !widget.app.overlay.transparent.value,
        );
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
          if (overlay.compact) {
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
          final layout = widget.app.settings.hud;
          return Scaffold(
            // See-through overlay: nothing but the tiles is painted.
            backgroundColor: overlay.seeThrough ? Colors.transparent : null,
            body: Focus(
              autofocus: true,
              onKeyEvent: _onKey,
              child: TrainingHud(
                data: hud,
                layout: layout,
                onTileRects: overlay.active ? overlay.updateTiles : null,
                // The bar only comes up at the top edge (or where the
                // rider moved it); before the start it stays visible.
                autoHideControls:
                    player.state != PlayerState.ready && !player.awaitingResume,
                controls: _ControlBar(
                  player: player,
                  overlay: overlay,
                  layout: layout,
                  onFinish: _confirmFinish,
                  onDevices: _openDevices,
                ),
                center: player.state == PlayerState.ready
                    ? _StartCard(player: player)
                    : player.connectionLost
                    ? _ConnectionCard(player: player, onDevices: _openDevices)
                    : player.awaitingResume
                    ? _ResumeCard(player: player)
                    : null,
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
    required this.layout,
    required this.onFinish,
    required this.onDevices,
  });
  final WorkoutPlayer player;
  final OverlayController overlay;
  final HudLayout layout;
  final VoidCallback onFinish;
  final VoidCallback onDevices;

  @override
  Widget build(BuildContext context) =>
      ListenableBuilder(listenable: layout, builder: (context, _) => _bar());

  Widget _bar() {
    final running = player.state == PlayerState.running;
    final started = player.state != PlayerState.ready;
    final pct = (player.intensity * 100).round();
    const gap = SizedBox(width: KkSpace.s);
    return HudPanel(
      padding: const EdgeInsets.symmetric(
        horizontal: KkSpace.xs,
        vertical: KkSpace.xs,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          HudDragArea(
            layout: layout,
            tile: HudTile.controls,
            child: const Tooltip(
              message: 'Steuerung verschieben',
              child: Padding(
                padding: EdgeInsets.all(KkSpace.s),
                child: Icon(Icons.drag_indicator, color: KkColors.inkFaint),
              ),
            ),
          ),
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
          gap,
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
          const _Divider(),
          Tooltip(
            message: 'Größe der Anzeigen',
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.format_size,
                  size: 18,
                  color: KkColors.inkMuted,
                ),
                SizedBox(
                  width: 120,
                  height: 40,
                  child: Slider(
                    value: layout.scale,
                    min: HudLayout.minScale,
                    max: HudLayout.maxScale,
                    divisions: 20,
                    label: '${(layout.scale * 100).round()} %',
                    onChanged: (v) => layout.scale = v,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Kacheln durchsichtiger',
            onPressed: () => layout.adjustOpacity(-5),
            icon: const Icon(Icons.opacity, size: 18),
          ),
          Text('${(layout.opacity * 100).round()} %', style: KkType.label),
          IconButton(
            tooltip: 'Kacheln deckender',
            onPressed: () => layout.adjustOpacity(5),
            icon: const Icon(Icons.add, size: 18),
          ),
          if (layout.style == HudStyle.tiles)
            IconButton(
              tooltip: 'Ansicht Minimal: nur Zahlen, Mitte frei (M)',
              onPressed: () => layout.style = HudStyle.minimal,
              icon: const Icon(Icons.crop_free),
            )
          else
            IconButton(
              tooltip: 'Ansicht Kacheln (M)',
              onPressed: () => layout.style = HudStyle.tiles,
              icon: const Icon(Icons.dashboard_outlined),
            ),
          IconButton(
            tooltip: 'Kacheln, Größe und Deckkraft zurücksetzen',
            onPressed: layout.isDefault ? null : layout.reset,
            icon: const Icon(Icons.restart_alt),
          ),
          const _Divider(),
          if (overlay.supported && !overlay.active)
            IconButton(
              tooltip: 'Overlay-Modus: Anzeigen über deinem Video (O)',
              onPressed: overlay.enter,
              icon: const Icon(Icons.picture_in_picture_alt),
            ),
          if (overlay.supported)
            IconButton(
              tooltip: 'Kleines Fenster: alles in einer Kachel (K)',
              onPressed: overlay.enterCompact,
              icon: const Icon(Icons.branding_watermark_outlined),
            ),
          if (overlay.active) ...[
            IconButton(
              tooltip: overlay.transparent.value
                  ? 'Hintergrund anzeigen, Klicks bleiben in der App (T)'
                  : 'Hintergrund durchsichtig, Klicks gehen zum Video (T)',
              isSelected: overlay.transparent.value,
              onPressed: () =>
                  overlay.setTransparent(!overlay.transparent.value),
              icon: const Icon(Icons.layers_clear),
              selectedIcon: const Icon(
                Icons.layers_clear,
                color: KkColors.accent,
              ),
            ),
            IconButton(
              tooltip: 'Großes Fenster (O)',
              onPressed: overlay.exit,
              icon: const Icon(Icons.open_in_full),
            ),
          ],
          _DevicesButton(devices: player.trainer, onPressed: onDevices),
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

class _Divider extends StatelessWidget {
  const _Divider();

  @override
  Widget build(BuildContext context) => Container(
    width: 1,
    height: 24,
    margin: const EdgeInsets.symmetric(horizontal: KkSpace.s),
    color: KkColors.line,
  );
}

/// Small buttons inside the compact overlay window.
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
          tooltip: 'Overlay über den ganzen Bildschirm (O)',
          onPressed: overlay.enter,
          icon: const Icon(Icons.picture_in_picture_alt, size: 18),
        ),
        IconButton(
          visualDensity: dense,
          tooltip: 'Großes Fenster (K)',
          onPressed: overlay.exit,
          icon: const Icon(Icons.open_in_full, size: 18),
        ),
      ],
    );
  }
}

/// Bluetooth button in the control bar; red while the trainer is gone.
class _DevicesButton extends StatelessWidget {
  const _DevicesButton({required this.devices, required this.onPressed});
  final TrainerTarget devices;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final ready = devices.trainerReady;
    return IconButton(
      tooltip: ready ? 'Geräte' : 'Geräte: Trainer nicht verbunden',
      onPressed: onPressed,
      icon: Icon(
        ready ? Icons.bluetooth_connected : Icons.bluetooth_disabled,
        color: ready ? null : KkColors.danger,
      ),
    );
  }
}

/// Shown while the workout is paused because the trainer dropped.
class _ConnectionCard extends StatelessWidget {
  const _ConnectionCard({required this.player, required this.onDevices});
  final WorkoutPlayer player;
  final VoidCallback onDevices;

  @override
  Widget build(BuildContext context) {
    final back = player.trainerBack;
    return HudPanel(
      child: Padding(
        padding: const EdgeInsets.all(KkSpace.l),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              back
                  ? 'Trainer wieder verbunden'
                  : 'Verbindung zum Trainer verloren',
              style: KkType.title,
            ),
            const SizedBox(height: KkSpace.s),
            Text(
              back
                  ? 'Lostreten oder Start drücken, dann geht es mit sanft '
                        'steigender Last weiter.'
                  : 'Das Workout ist pausiert. Die App verbindet den Trainer '
                        'von selbst neu.',
              style: KkType.body.copyWith(color: KkColors.inkMuted),
              textAlign: TextAlign.center,
            ),
            if (!back) ...[
              const SizedBox(height: KkSpace.m),
              const SizedBox(width: 160, child: LinearProgressIndicator()),
            ],
            const SizedBox(height: KkSpace.l),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                OutlinedButton.icon(
                  onPressed: onDevices,
                  icon: const Icon(Icons.bluetooth),
                  label: const Text('Geräte'),
                ),
                const SizedBox(width: KkSpace.s),
                FilledButton.icon(
                  autofocus: true,
                  onPressed: player.start,
                  icon: const Icon(Icons.play_arrow),
                  label: Text(back ? 'Start' : 'Ohne Trainer weiter'),
                ),
              ],
            ),
          ],
        ),
      ),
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

/// Shown after crash recovery until the rider continues.
class _ResumeCard extends StatelessWidget {
  const _ResumeCard({required this.player});
  final WorkoutPlayer player;

  @override
  Widget build(BuildContext context) {
    final ridden = formatClock(Duration(seconds: player.samples.length));
    return HudPanel(
      child: Padding(
        padding: const EdgeInsets.all(KkSpace.l),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(player.workout.name, style: KkType.title),
            const SizedBox(height: KkSpace.s),
            Text('Unterbrochen nach $ridden Fahrzeit', style: KkType.body),
            const SizedBox(height: KkSpace.l),
            FilledButton.icon(
              autofocus: true,
              onPressed: player.start,
              icon: const Icon(Icons.play_arrow),
              label: const Text('Weiterfahren'),
            ),
            const SizedBox(height: KkSpace.s),
            Text(
              'oder einfach lostreten',
              style: KkType.body.copyWith(color: KkColors.inkMuted),
            ),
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
        RideFeedback(app: app, player: player),
        for (final (label, value) in rows)
          ListTile(
            title: Text(label),
            trailing: Text(value, style: KkType.metricM),
          ),
        FtpTestCard(app: app, player: player),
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
