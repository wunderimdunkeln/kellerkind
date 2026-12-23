import 'package:material_ui/material_ui.dart';

import '../../theme/tokens.dart';
import 'hud_data.dart';
import 'workout_profile.dart';

/// Everything from the training overlay in one small block, for overlay
/// mode where the whole window floats over a video.
class CompactHud extends StatelessWidget {
  const CompactHud({super.key, required this.data, this.controls, this.note});

  final TrainingHudData data;

  /// A row of buttons shown at the top right.
  final Widget? controls;

  /// Shown next to the remaining time while there is no cue.
  final String? note;

  @override
  Widget build(BuildContext context) {
    final free = data.targetPower == 0;
    final zone = PowerZone.of(data.targetPower / data.ftp);
    return Container(
      color: KkColors.surface,
      padding: const EdgeInsets.all(KkSpace.m),
      child: DefaultTextStyle(
        style: KkType.body,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(width: 4, height: 28, color: zone.color),
                const SizedBox(width: KkSpace.s),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        data.intervalName,
                        style: KkType.label,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        '${formatClock(data.intervalRemaining)}'
                        '${data.paused ? '  ·  Pause' : ''}',
                        style: KkType.metricM,
                      ),
                    ],
                  ),
                ),
                ?controls,
              ],
            ),
            const SizedBox(height: KkSpace.s),
            Row(
              children: [
                _Metric(
                  label: 'Ziel',
                  value: free ? 'frei' : '${data.targetPower}',
                  unit: free ? '' : 'W',
                  color: free ? null : KkColors.accent,
                ),
                _Metric(
                  label: 'Leistung',
                  trace: TraceKey.power(),
                  value: data.power?.toString() ?? '–',
                  unit: 'W',
                ),
                _Metric(
                  label: 'Puls',
                  trace: TraceKey.heartRate(),
                  value: data.heartRate?.toString() ?? '–',
                  unit: 'bpm',
                ),
                _Metric(
                  label: 'Kadenz',
                  value: data.cadence?.round().toString() ?? '–',
                  unit: 'rpm',
                ),
              ],
            ),
            const SizedBox(height: KkSpace.s),
            Expanded(
              child: WorkoutProfile(
                segments: data.segments,
                progress: data.progress,
                showFtpLine: false,
                trace: data.trace,
                ftp: data.ftp,
              ),
            ),
            const SizedBox(height: KkSpace.xs),
            if (data.cue != null)
              Container(
                decoration: const BoxDecoration(
                  border: Border(
                    left: BorderSide(color: KkColors.accent, width: 3),
                  ),
                ),
                padding: const EdgeInsets.only(left: KkSpace.s),
                child: Text(
                  data.cue!,
                  style: KkType.body.copyWith(fontWeight: FontWeight.w600),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              )
            else
              Text(
                ['Rest ${formatClock(data.remaining)}', ?note].join('  ·  '),
                style: KkType.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
          ],
        ),
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({
    required this.label,
    required this.value,
    required this.unit,
    this.color,
    this.trace,
  });

  final String label;
  final String value;
  final String unit;
  final Color? color;

  /// Key of this value's line in the profile.
  final Widget? trace;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Flexible(
              child: Text(
                label,
                style: KkType.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (trace != null) ...[const SizedBox(width: KkSpace.xs), trace!],
          ],
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(value, style: KkType.metricM.copyWith(color: color)),
            const SizedBox(width: 2),
            Text(unit, style: KkType.unit),
          ],
        ),
      ],
    ),
  );
}
