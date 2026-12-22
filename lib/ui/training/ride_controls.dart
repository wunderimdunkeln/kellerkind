/// Buttons and cards that workouts and route rides share.
library;

import 'package:material_ui/material_ui.dart';

import '../../overlay/overlay_window.dart';
import '../../player/trainer_target.dart';
import '../../player/workout_player.dart' show PlayerState;
import '../../theme/tokens.dart';
import 'hud_layout.dart';
import 'training_hud.dart';

/// The bar of buttons during a ride: pause, the buttons of this kind of ride
/// ([rideButtons]), how the tiles look, overlay modes, devices and stop.
class RideControlBar extends StatelessWidget {
  const RideControlBar({
    super.key,
    required this.state,
    required this.onTogglePause,
    required this.rideButtons,
    required this.trainer,
    required this.finishTooltip,
    required this.overlay,
    required this.layout,
    required this.onFinish,
    required this.onDevices,
  });
  final PlayerState state;
  final VoidCallback onTogglePause;
  final List<Widget> rideButtons;
  final TrainerTarget trainer;
  final String finishTooltip;
  final OverlayController overlay;
  final HudLayout layout;
  final VoidCallback onFinish;
  final VoidCallback onDevices;

  @override
  Widget build(BuildContext context) =>
      ListenableBuilder(listenable: layout, builder: (context, _) => _bar());

  Widget _bar() {
    final running = state == PlayerState.running;
    final started = state != PlayerState.ready;
    // Shrinks in a window that is too narrow, so no button is cut off.
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: HudPanel(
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
              onPressed: started ? onTogglePause : null,
              icon: Icon(running ? Icons.pause : Icons.play_arrow),
            ),
            ...rideButtons,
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
            _DevicesButton(devices: trainer, onPressed: onDevices),
            IconButton(
              tooltip: finishTooltip,
              onPressed: onFinish,
              icon: const Icon(Icons.stop),
            ),
          ],
        ),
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
class CompactControls extends StatelessWidget {
  const CompactControls({
    super.key,
    required this.state,
    required this.onTogglePause,
    required this.overlay,
  });
  final PlayerState state;

  /// Also starts a ride that has not begun yet.
  final VoidCallback onTogglePause;
  final OverlayController overlay;

  @override
  Widget build(BuildContext context) {
    final running = state == PlayerState.running;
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
          onPressed: onTogglePause,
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

/// Shown while the ride is paused because the trainer dropped.
class ConnectionCard extends StatelessWidget {
  const ConnectionCard({
    super.key,
    required this.what,
    required this.back,
    required this.onStart,
    required this.onDevices,
  });

  /// What is paused, with its article: "Das Workout".
  final String what;

  /// The trainer is connected again.
  final bool back;
  final VoidCallback onStart;
  final VoidCallback onDevices;

  @override
  Widget build(BuildContext context) {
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
                  : '$what ist pausiert. Die App verbindet den Trainer '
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
                  onPressed: onStart,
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
