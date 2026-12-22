import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app_state.dart';
import '../../coach/history.dart';
import '../../coach/strava_history.dart' show categoryForIntensity;
import '../../export/ride_export_dialog.dart';
import '../../export/strava_exporter.dart';
import '../../overlay/overlay_window.dart';
import '../../player/workout_player.dart' show PlayerState;
import '../../routes/environment/environment_loader.dart';
import '../../routes/route_checkpoint.dart';
import '../../routes/route_cues.dart';
import '../../routes/route_player.dart';
import '../../routes/route_profile.dart';
import '../../theme/tokens.dart';
import '../coach/ride_feedback.dart';
import '../devices_screen.dart';
import '../training/hud_layout.dart';
import '../training/ride_controls.dart';
import '../training/training_hud.dart';
import 'rider/route_camera.dart';
import 'route_hud.dart';
import 'route_scene.dart';
import 'theme_picker.dart';

/// Riding a route: the generated road fills the screen, with the same
/// movable tiles as in a workout on top. In see-through overlay mode the
/// road is left out, so a video behind the app stays visible.
///
/// Keys: Space = Pause/Weiter, ↑/↓ = Steigung am Trainer ±10 %, C = Kamera,
/// and O, K, T, M as in a workout.
class RouteRideScreen extends StatefulWidget {
  const RouteRideScreen({
    super.key,
    required this.app,
    required this.route,
    this.resume,
    this.saveOnly = false,
  });

  final AppState app;
  final RouteProfile route;

  /// An interrupted ride to continue (crash recovery).
  final RouteCheckpoint? resume;

  /// With [resume]: end the ride at once and show the summary.
  final bool saveOnly;

  @override
  State<RouteRideScreen> createState() => _RouteRideScreenState();
}

class _RouteRideScreenState extends State<RouteRideScreen> {
  late final RoutePlayer player;
  RouteCheckpointer? _checkpointer;

  /// Makes the real surroundings while riding, starting with the first view.
  late final EnvironmentLoader _surroundings = EnvironmentLoader(
    route: widget.route,
    store: _app.routes,
    source: _app.environmentSource,
  );

  AppState get _app => widget.app;
  OverlayController get _overlay => _app.overlay;

  @override
  void initState() {
    super.initState();
    final devices = _app.devices;
    metrics() {
      final m = devices.metrics;
      return (
        power: m.power,
        cadence: m.cadence,
        heartRate: m.heartRate,
        speed: m.speed,
      );
    }

    final physics = _app.speedProfile.value;
    final effect = _app.settings.routeTrainerEffect.value;
    player =
        widget.resume?.toPlayer(
          trainer: devices,
          readMetrics: metrics,
          physics: physics,
          trainerEffect: effect,
        ) ??
        RoutePlayer(
          route: widget.route,
          ftp: _app.ftp.value,
          trainer: devices,
          readMetrics: metrics,
          physics: physics,
          trainerEffect: effect,
        );
    final store = _app.rides;
    if (store != null) _checkpointer = RouteCheckpointer(player, store);
    if (widget.saveOnly) {
      player.finish();
    } else {
      player.armAutoStart();
      unawaited(_surroundings.run(() => player.distance));
    }
    _app.closeGuard.activate(_confirmClose);
  }

  @override
  void dispose() {
    _app.closeGuard.deactivate();
    _overlay.exit();
    player.finish();
    _checkpointer?.dispose();
    _surroundings.dispose();
    player.dispose();
    super.dispose();
  }

  Future<bool> _ask({
    required String title,
    required String text,
    required String yes,
  }) async {
    final answer = await _overlay.whileCapturingAll(
      () => showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(text),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(yes),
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
    return answer == true;
  }

  Future<bool> _confirmClose() async {
    final s = player.state;
    if (s == PlayerState.ready || s == PlayerState.finished) return true;
    await _checkpointer?.save();
    if (!mounted) return true;
    return _ask(
      title: 'Kellerkind schließen?',
      text:
          'Deine Fahrt ist zwischengespeichert. Beim nächsten Start kannst '
          'du weiterfahren oder sie speichern.',
      yes: 'Schließen',
    );
  }

  Future<void> _confirmFinish() async {
    if (player.state == PlayerState.ready) {
      await _overlay.exit();
      if (mounted) Navigator.of(context).pop();
      return;
    }
    final quit = await _ask(
      title: 'Fahrt beenden?',
      text: 'Deine bisherige Fahrt wird zusammengefasst.',
      yes: 'Beenden',
    );
    if (quit) {
      await _overlay.exit();
      player.finish();
    }
  }

  Future<void> _openDevices() => _overlay.whileCapturingAll(
    () => Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DevicesScreen(manager: _app.devices),
      ),
    ),
  );

  void _adjustEffect(int percent) {
    player.adjustTrainerEffect(percent);
    _app.settings.routeTrainerEffect.value = player.trainerEffect;
  }

  void _switchCamera() {
    final camera = _app.settings.routeCamera;
    camera.value = camera.value.other;
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent || player.state == PlayerState.finished) {
      return KeyEventResult.ignored;
    }
    switch (e.logicalKey) {
      case LogicalKeyboardKey.space:
        player.togglePause();
      case LogicalKeyboardKey.arrowUp:
        _adjustEffect(10);
      case LogicalKeyboardKey.arrowDown:
        _adjustEffect(-10);
      case LogicalKeyboardKey.keyC:
        _switchCamera();
      case LogicalKeyboardKey.keyO:
        _overlay.toggle();
      case LogicalKeyboardKey.keyK:
        _overlay.compact ? _overlay.exit() : _overlay.enterCompact();
      case LogicalKeyboardKey.keyM:
        final hud = _app.settings.hud;
        hud.style = hud.style == HudStyle.tiles
            ? HudStyle.minimal
            : HudStyle.tiles;
      case LogicalKeyboardKey.keyT when _overlay.active:
        _overlay.setTransparent(!_overlay.transparent.value);
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  List<Widget> _effectButtons() {
    final percent = (player.trainerEffect * 100).round();
    return [
      const SizedBox(width: KkSpace.s),
      IconButton(
        tooltip: 'Weniger Steigung am Trainer (↓)',
        onPressed: percent == 0 ? null : () => _adjustEffect(-10),
        icon: const Icon(Icons.remove),
      ),
      Tooltip(
        message:
            'So viel der Steigung stellt der Trainer ein. Das Tempo '
            'richtet sich immer nach der echten Steigung.',
        child: Row(
          children: [
            const Icon(Icons.terrain, size: 18, color: KkColors.inkMuted),
            const SizedBox(width: KkSpace.xs),
            Text('$percent %', style: KkType.label),
          ],
        ),
      ),
      IconButton(
        tooltip: 'Mehr Steigung am Trainer (↑)',
        onPressed: percent == 100 ? null : () => _adjustEffect(10),
        icon: const Icon(Icons.add),
      ),
      if (!_overlay.seeThrough)
        ValueListenableBuilder(
          valueListenable: _app.settings.routeCamera,
          builder: (context, camera, _) => IconButton(
            tooltip: 'Kamera: ${camera.other.label} (C)',
            onPressed: _switchCamera,
            icon: Icon(camera.other.icon),
          ),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([player, _app.devices, _overlay]),
    builder: (context, _) => PopScope(
      canPop:
          player.state == PlayerState.ready ||
          player.state == PlayerState.finished,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmFinish();
      },
      child: _screen(),
    ),
  );

  Widget _screen() {
    if (player.state == PlayerState.finished) {
      if (_overlay.active) _overlay.exit();
      return Scaffold(
        appBar: AppBar(title: Text(widget.route.name)),
        body: _RouteSummary(app: _app, player: player),
      );
    }
    final m = _app.devices.metrics;
    final data = routeHudData(
      player,
      power: m.power,
      heartRate: m.heartRate,
      cadence: m.cadence,
    );
    if (_overlay.compact) {
      return Scaffold(
        body: Focus(
          autofocus: true,
          onKeyEvent: _onKey,
          child: OverlayDragArea(
            window: _overlay.window,
            child: RouteCompactHud(
              player: player,
              data: data,
              controls: CompactControls(
                state: player.state,
                onTogglePause: player.togglePause,
                overlay: _overlay,
              ),
            ),
          ),
        ),
      );
    }
    final layout = _app.settings.hud;
    return Scaffold(
      backgroundColor: _overlay.seeThrough ? Colors.transparent : null,
      body: Focus(
        autofocus: true,
        onKeyEvent: _onKey,
        child: TrainingHud(
          data: data,
          layout: layout,
          background: _overlay.seeThrough
              ? null
              : ListenableBuilder(
                  listenable: Listenable.merge([
                    _app.settings.routeTheme,
                    _app.settings.routeCamera,
                  ]),
                  builder: (context, _) => RouteScene(
                    player: player,
                    environment: _surroundings.environment,
                    theme: _app.settings.routeTheme.value,
                    camera: _app.settings.routeCamera.value,
                  ),
                ),
          tiles: (style, opacity) => routeTiles(player, data, style, opacity),
          onTileRects: _overlay.active ? _overlay.updateTiles : null,
          autoHideControls:
              player.state != PlayerState.ready && !player.awaitingResume,
          controls: RideControlBar(
            state: player.state,
            onTogglePause: player.togglePause,
            trainer: player.trainer,
            finishTooltip: 'Fahrt beenden',
            rideButtons: _effectButtons(),
            overlay: _overlay,
            layout: layout,
            onFinish: _confirmFinish,
            onDevices: _openDevices,
          ),
          center: switch (player.state) {
            PlayerState.ready => _StartCard(
              player: player,
              theme: _app.settings.routeTheme,
              camera: _app.settings.routeCamera,
            ),
            _ when player.connectionLost => ConnectionCard(
              what: 'Die Fahrt',
              back: player.trainerBack,
              onStart: player.start,
              onDevices: _openDevices,
            ),
            _ when player.awaitingResume => _StartCard(
              player: player,
              theme: _app.settings.routeTheme,
              camera: _app.settings.routeCamera,
            ),
            _ => null,
          },
        ),
      ),
    );
  }
}

/// Before the start, and after crash recovery until the rider goes on.
class _StartCard extends StatelessWidget {
  const _StartCard({
    required this.player,
    required this.theme,
    required this.camera,
  });
  final RoutePlayer player;
  final ValueNotifier<RouteTheme> theme;
  final ValueNotifier<RouteCamera> camera;

  @override
  Widget build(BuildContext context) {
    final r = player.route;
    final muted = KkType.body.copyWith(color: KkColors.inkMuted);
    // Shrinks in a low window, so the start button stays in view.
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: HudPanel(
        child: Padding(
          padding: const EdgeInsets.all(KkSpace.l),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(r.name, style: KkType.title, textAlign: TextAlign.center),
                const SizedBox(height: KkSpace.s),
                Text(
                  player.awaitingResume
                      ? 'Unterbrochen bei ${formatDistance(player.distance)} '
                            'von ${formatDistance(r.lengthM)}'
                      : '${formatDistance(r.lengthM)} · '
                            '${r.gainM.round()} Höhenmeter',
                  style: KkType.body,
                ),
                if (!player.trainer.trainerReady) ...[
                  const SizedBox(height: KkSpace.s),
                  Text(
                    'Kein Trainer verbunden: Ohne Leistungswerte bewegst du '
                    'dich nicht vorwärts.',
                    style: muted,
                    textAlign: TextAlign.center,
                  ),
                ],
                const SizedBox(height: KkSpace.l),
                ThemePicker(theme: theme, alignment: CrossAxisAlignment.center),
                const SizedBox(height: KkSpace.m),
                CameraPicker(
                  camera: camera,
                  alignment: CrossAxisAlignment.center,
                ),
                const SizedBox(height: KkSpace.l),
                FilledButton.icon(
                  autofocus: true,
                  onPressed: player.start,
                  icon: const Icon(Icons.play_arrow),
                  label: Text(player.awaitingResume ? 'Weiterfahren' : 'Start'),
                ),
                const SizedBox(height: KkSpace.s),
                Text('oder einfach lostreten', style: muted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Entry for the training history; null for rides under five minutes.
/// Without power there is no load to count, but the ride still shows up.
CompletedRide? completedRouteRide(
  RoutePlayer player, {
  RideFeeling? feeling,
  int? rpe,
}) {
  final s = player.summary;
  final start = player.recording?.start;
  if (s.durationSec < 300 || start == null) return null;
  return CompletedRide(
    date: start,
    workoutId: '$routeWorkoutPrefix${player.route.id}',
    category: categoryForIntensity((s.normalizedPower ?? 0) / player.ftp),
    durationSec: s.durationSec,
    tss: (s.tss ?? 0).toDouble(),
    feeling: feeling,
    rpe: rpe,
    ftp: player.ftp,
  );
}

class _RouteSummary extends StatelessWidget {
  const _RouteSummary({required this.app, required this.player});
  final AppState app;
  final RoutePlayer player;

  Future<void> _export(BuildContext context) async {
    final exporter = await StravaExporter.forProfile('default');
    if (!context.mounted) return;
    await showRideExportDialog(
      context,
      ride: player.recording!,
      exporter: exporter,
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = player.summary;
    String v(int? x, String unit) => x == null ? '–' : '$x $unit'.trim();
    final average = s.durationSec == 0 ? 0.0 : player.distance / s.durationSec;
    final rows = [
      ('Distanz', formatDistance(player.distance)),
      ('Höhenmeter', '${player.climbed.round()} m'),
      ('Dauer', formatClock(Duration(seconds: s.durationSec))),
      ('Ø Tempo', '${formatSpeed(average)} km/h'),
      ('Ø Leistung', v(s.avgPower, 'W')),
      ('Normalized Power', v(s.normalizedPower, 'W')),
      ('TSS', v(s.tss, '')),
      ('Ø Puls', v(s.avgHeartRate, 'bpm')),
      ('Max. Puls', v(s.maxHeartRate, 'bpm')),
      ('Ø Trittfrequenz', v(s.avgCadence, 'rpm')),
    ];
    final done = player.distance >= player.route.lengthM;
    return ListView(
      padding: const EdgeInsets.all(KkSpace.xl),
      children: [
        Text(done ? 'Im Ziel!' : 'Fahrt beendet', style: KkType.title),
        RideFeedback(
          app: app,
          rideOf: ({feeling, rpe}) =>
              completedRouteRide(player, feeling: feeling, rpe: rpe),
        ),
        for (final (label, value) in rows)
          ListTile(
            title: Text(label),
            trailing: Text(value, style: KkType.metricM),
          ),
        if (player.recording?.samples.isNotEmpty ?? false)
          FilledButton.icon(
            onPressed: () => _export(context),
            icon: const Icon(Icons.upload),
            label: const Text('Als FIT speichern / zu Strava hochladen'),
          ),
        const SizedBox(height: KkSpace.s),
        OutlinedButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Zurück zur Strecke'),
        ),
      ],
    );
  }
}
