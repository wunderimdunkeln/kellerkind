import 'package:material_ui/material_ui.dart';

import '../ble/device_manager.dart';
import 'design_preview.dart';

/// Test screen for step 1: connect trainer and strap, see live values and
/// set an ERG target power by hand.
class DevicesScreen extends StatefulWidget {
  const DevicesScreen({super.key, required this.manager});

  final DeviceManager manager;

  @override
  State<DevicesScreen> createState() => _DevicesScreenState();
}

class _DevicesScreenState extends State<DevicesScreen> {
  DeviceManager get manager => widget.manager;

  @override
  void initState() {
    super.initState();
    // Whoever opens this page is waiting for a device.
    manager.connectNow();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: manager,
      builder: (context, _) => Scaffold(
        appBar: AppBar(
          title: const Text('Geräte'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const DesignPreviewScreen(),
                ),
              ),
              child: const Text('Designsprache'),
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _MetricsRow(metrics: manager.metrics),
            const SizedBox(height: 16),
            _ErgCard(manager: manager),
            const SizedBox(height: 16),
            _ConnectedCard(manager: manager),
            if (manager.lastError != null) ...[
              const SizedBox(height: 16),
              Card(
                color: Theme.of(context).colorScheme.errorContainer,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(manager.lastError!),
                ),
              ),
            ],
            const SizedBox(height: 16),
            _ScanCard(manager: manager),
          ],
        ),
      ),
    );
  }
}

class _MetricsRow extends StatelessWidget {
  const _MetricsRow({required this.metrics});
  final LiveMetrics metrics;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 12,
      runSpacing: 12,
      children: [
        _Tile(label: 'Leistung', value: metrics.power?.toString(), unit: 'W'),
        _Tile(
          label: 'Trittfrequenz',
          value: metrics.cadence?.round().toString(),
          unit: 'rpm',
        ),
        _Tile(label: 'Puls', value: metrics.heartRate?.toString(), unit: 'bpm'),
        _Tile(
          label: 'Geschwindigkeit',
          value: metrics.speed?.toStringAsFixed(1),
          unit: 'km/h',
        ),
      ],
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.label, required this.value, required this.unit});
  final String label;
  final String? value;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return SizedBox(
      width: 160,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: t.labelMedium),
              Text(value ?? '–', style: t.displaySmall),
              Text(unit, style: t.bodySmall),
            ],
          ),
        ),
      ),
    );
  }
}

class _ErgCard extends StatelessWidget {
  const _ErgCard({required this.manager});
  final DeviceManager manager;

  @override
  Widget build(BuildContext context) {
    final enabled = manager.trainerState == LinkState.connected;
    final target = manager.targetPower ?? 100;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'ERG-Modus: Zielleistung ${manager.targetPower ?? '–'} W',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (enabled && !manager.hasControl)
              const Text(
                'Warte auf Freigabe der Steuerung durch den Trainer …',
              ),
            Row(
              children: [
                for (final step in [-25, -5])
                  _StepButton(
                    step: step,
                    onPressed: enabled
                        ? () => manager.setTargetPower(target + step)
                        : null,
                  ),
                Expanded(
                  child: Slider(
                    min: 0,
                    max: 600,
                    divisions: 120,
                    value: target.clamp(0, 600).toDouble(),
                    label: '$target W',
                    onChanged: enabled
                        ? (v) => manager.setTargetPower(v.round())
                        : null,
                  ),
                ),
                for (final step in [5, 25])
                  _StepButton(
                    step: step,
                    onPressed: enabled
                        ? () => manager.setTargetPower(target + step)
                        : null,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _StepButton extends StatelessWidget {
  const _StepButton({required this.step, required this.onPressed});
  final int step;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 2),
    child: OutlinedButton(
      onPressed: onPressed,
      child: Text(step > 0 ? '+$step' : '$step'),
    ),
  );
}

class _ConnectedCard extends StatelessWidget {
  const _ConnectedCard({required this.manager});
  final DeviceManager manager;

  String _label(LinkState s, String? name) => switch (s) {
    LinkState.connected => 'Verbunden: ${name ?? 'unbekannt'}',
    LinkState.connecting => 'Verbinde mit ${name ?? '…'}',
    LinkState.reconnecting =>
      'Suche ${name ?? 'Gerät'} und verbinde automatisch …',
    LinkState.disconnected =>
      name == null ? 'Noch nicht gekoppelt' : 'Getrennt: $name',
  };

  Widget _row(DeviceRole role, IconData icon, String title, String? name) {
    final state = manager.stateOf(role);
    final trainer = role == DeviceRole.trainer;
    return ListTile(
      leading: Icon(icon),
      title: Text(title),
      subtitle: Text(_label(state, name)),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (state == LinkState.connected || state == LinkState.connecting)
            TextButton(
              onPressed: trainer
                  ? manager.disconnectTrainer
                  : manager.disconnectHeartRate,
              child: const Text('Trennen'),
            )
          else if (state == LinkState.disconnected &&
              manager.remembered(role) != null)
            TextButton(
              onPressed: () => manager.connectRemembered(role),
              child: const Text('Verbinden'),
            ),
          if (manager.remembered(role) != null)
            TextButton(
              onPressed: () => manager.forget(role),
              child: const Text('Vergessen'),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Column(
        children: [
          const ListTile(
            dense: true,
            title: Text(
              'Gekoppelte Geräte verbindet die App beim Start und nach einem '
              'Abbruch von selbst. „Trennen“ gilt bis zum nächsten Start, '
              '„Vergessen“ hebt die Kopplung auf.',
            ),
          ),
          _row(
            DeviceRole.trainer,
            Icons.pedal_bike,
            'Smarttrainer',
            manager.trainerName,
          ),
          _row(
            DeviceRole.heartRate,
            Icons.favorite,
            'Pulsgurt',
            manager.hrName,
          ),
        ],
      ),
    );
  }
}

class _ScanCard extends StatelessWidget {
  const _ScanCard({required this.manager});
  final DeviceManager manager;

  @override
  Widget build(BuildContext context) {
    final devices = manager.foundDevices;
    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            title: const Text('Neue Geräte suchen'),
            subtitle: const Text(
              'Trainer und Pulsgurt einschalten, Gurt kurz anfeuchten. '
              'Gekoppelte Geräte stehen oben, nicht in dieser Liste.',
            ),
            trailing: FilledButton.icon(
              onPressed: manager.scanning
                  ? manager.stopScan
                  : manager.startScan,
              icon: Icon(
                manager.scanning ? Icons.stop : Icons.bluetooth_searching,
              ),
              label: Text(manager.scanning ? 'Stopp' : 'Suchen'),
            ),
          ),
          if (manager.scanning) const LinearProgressIndicator(),
          for (final d in devices)
            ListTile(
              leading: Icon(
                d.role == DeviceRole.trainer
                    ? Icons.pedal_bike
                    : Icons.favorite,
              ),
              title: Text(d.name),
              subtitle: Text(
                d.role == DeviceRole.trainer
                    ? 'Smarttrainer (FTMS)'
                    : 'Herzfrequenz',
              ),
              trailing: TextButton(
                onPressed: () => manager.connect(d),
                child: const Text('Verbinden'),
              ),
            ),
        ],
      ),
    );
  }
}
