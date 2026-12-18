import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../ble/device_manager.dart';
import '../player/workout_player.dart';
import '../workouts/workout.dart';
import 'workout_profile.dart';
import 'zones.dart';

/// The ride itself: big numbers, interval timer, text cues and controls.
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

  @override
  void initState() {
    super.initState();
    final devices = widget.app.devices;
    player = WorkoutPlayer(
      workout: widget.workout,
      ftp: widget.ftp,
      trainer: devices,
      readMetrics: () => (
        power: devices.metrics.power,
        cadence: devices.metrics.cadence,
        heartRate: devices.metrics.heartRate,
      ),
    );
  }

  @override
  void dispose() {
    if (player.state != PlayerState.finished) player.finish();
    player.dispose();
    super.dispose();
  }

  Future<bool> _confirmQuit() async {
    if (player.state == PlayerState.ready ||
        player.state == PlayerState.finished) {
      return true;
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
    if (quit == true) player.finish();
    return false;
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final nav = Navigator.of(context);
        if (await _confirmQuit()) nav.pop();
      },
      child: ListenableBuilder(
        listenable: Listenable.merge([player, widget.app.devices]),
        builder: (context, _) => Scaffold(
          appBar: AppBar(title: Text(widget.workout.name)),
          body: player.state == PlayerState.finished
              ? _Summary(summary: player.summary, ftp: widget.ftp)
              : _Ride(player: player, metrics: widget.app.devices.metrics),
        ),
      ),
    );
  }
}

class _Ride extends StatelessWidget {
  const _Ride({required this.player, required this.metrics});
  final WorkoutPlayer player;
  final LiveMetrics metrics;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final seg = player.currentSegment;
    final target = player.targetWatts;
    final cue = player.cueText;
    final next = player.nextSegment;

    String nextLabel() {
      if (next == null) return 'Danach: Ende';
      final w = player.nextTargetWatts;
      return 'Danach: ${formatDuration(next.durationSec)} '
          '${w == null ? 'freie Fahrt' : '@ $w W'}';
    }

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: _Big(
                  label: 'Ziel',
                  value: target?.toString() ?? 'frei',
                  unit: target == null ? '' : 'W',
                  color: zoneColor(target == null ? null : target / player.ftp),
                ),
              ),
              Expanded(
                child: _Big(
                  label: 'Leistung',
                  value: metrics.power?.toString() ?? '–',
                  unit: 'W',
                ),
              ),
              Expanded(
                child: _Big(
                  label: 'Intervall',
                  value: formatDuration(player.segmentRemaining),
                  unit: seg?.cadence != null ? '${seg!.cadence} rpm' : '',
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _Big(
                  label: 'Trittfrequenz',
                  value: metrics.cadence?.round().toString() ?? '–',
                  unit: 'rpm',
                  small: true,
                ),
              ),
              Expanded(
                child: _Big(
                  label: 'Puls',
                  value: metrics.heartRate?.toString() ?? '–',
                  unit: 'bpm',
                  small: true,
                ),
              ),
              Expanded(
                child: _Big(
                  label: 'Restzeit',
                  value: formatDuration(player.totalRemaining),
                  unit: '',
                  small: true,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 300),
            child: Card(
              key: ValueKey(cue),
              color: cue == null
                  ? Colors.transparent
                  : Theme.of(context).colorScheme.primaryContainer,
              elevation: 0,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  cue ?? ' ',
                  style: t.headlineSmall,
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          ),
          const Spacer(),
          Text(nextLabel(), style: t.titleMedium),
          const SizedBox(height: 8),
          WorkoutProfile(
            workout: player.workout,
            progressSec: player.elapsed,
            height: 110,
          ),
          const SizedBox(height: 16),
          _Controls(player: player),
        ],
      ),
    );
  }
}

class _Big extends StatelessWidget {
  const _Big({
    required this.label,
    required this.value,
    required this.unit,
    this.color,
    this.small = false,
  });

  final String label;
  final String value;
  final String unit;
  final Color? color;
  final bool small;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            Text(label, style: t.labelLarge),
            Text(
              value,
              style: (small ? t.headlineMedium : t.displayMedium)?.copyWith(
                color: color,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            Text(unit, style: t.bodySmall),
          ],
        ),
      ),
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls({required this.player});
  final WorkoutPlayer player;

  @override
  Widget build(BuildContext context) {
    final running = player.state == PlayerState.running;
    final pct = (player.intensity * 100).round();
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        IconButton.outlined(
          tooltip: 'Intensität −1 %',
          onPressed: () => player.adjustIntensity(-1),
          icon: const Icon(Icons.remove),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Text('Intensität $pct %'),
        ),
        IconButton.outlined(
          tooltip: 'Intensität +1 %',
          onPressed: () => player.adjustIntensity(1),
          icon: const Icon(Icons.add),
        ),
        const SizedBox(width: 24),
        FilledButton.icon(
          onPressed: player.togglePause,
          icon: Icon(running ? Icons.pause : Icons.play_arrow),
          label: Text(
            player.state == PlayerState.ready
                ? 'Start'
                : running
                ? 'Pause'
                : 'Weiter',
          ),
        ),
        const SizedBox(width: 12),
        OutlinedButton.icon(
          onPressed: player.state == PlayerState.ready
              ? null
              : player.skipSegment,
          icon: const Icon(Icons.skip_next),
          label: const Text('Intervall überspringen'),
        ),
      ],
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary({required this.summary, required this.ftp});
  final RideSummary summary;
  final int ftp;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    String v(int? x, String unit) => x == null ? '–' : '$x $unit';
    final rows = [
      ('Dauer', formatDuration(summary.durationSec)),
      ('Ø Leistung', v(summary.avgPower, 'W')),
      ('Normalized Power', v(summary.normalizedPower, 'W')),
      ('TSS', v(summary.tss, '')),
      ('Ø Puls', v(summary.avgHeartRate, 'bpm')),
      ('Max. Puls', v(summary.maxHeartRate, 'bpm')),
      ('Ø Trittfrequenz', v(summary.avgCadence, 'rpm')),
    ];
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Text('Geschafft!', style: t.headlineMedium),
        const SizedBox(height: 16),
        for (final (label, value) in rows)
          ListTile(
            title: Text(label),
            trailing: Text(value, style: t.titleLarge),
          ),
        const SizedBox(height: 16),
        Text(
          'Fahrten werden ab Schritt 3 im Profil gespeichert.',
          style: t.bodySmall,
        ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Zurück zur Übersicht'),
        ),
      ],
    );
  }
}
