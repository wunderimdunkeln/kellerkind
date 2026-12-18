import 'package:material_ui/material_ui.dart';

import '../../theme/tokens.dart';
import 'hud_data.dart';
import 'workout_profile.dart';

/// The in-ride overlay. Everything sits on the edges of the screen so the
/// middle stays free for a video playing behind the app:
///
///  * top left: current interval and its countdown, plus what comes next
///  * top right: total time and progress
///  * bottom: one band with power/target, heart rate, cadence and the
///    workout profile
///  * above the band on the left: the coach cue, only while one is active
///
/// The HUD paints no background of its own; put it in a [Stack] above the
/// video (or pass [background]).
class TrainingHud extends StatelessWidget {
  const TrainingHud({
    super.key,
    required this.data,
    this.background,
    this.panelOpacity = 0.92,
  });

  final TrainingHudData data;
  final Widget? background;

  /// Opacity of the white panels, 0..1. Lower values let more video through.
  final double panelOpacity;

  @override
  Widget build(BuildContext context) {
    const edge = KkSpace.l;
    return DefaultTextStyle(
      style: KkType.body,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ?background,
          Positioned(
            top: edge,
            left: edge,
            child: _IntervalPanel(data: data, opacity: panelOpacity),
          ),
          Positioned(
            top: edge,
            right: edge,
            child: _TotalPanel(data: data, opacity: panelOpacity),
          ),
          Positioned(
            left: edge,
            right: edge,
            bottom: edge,
            child: _BottomBand(data: data, opacity: panelOpacity),
          ),
          Positioned(
            left: edge,
            bottom: edge + _BottomBand.height + KkSpace.s,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              child: data.cue == null
                  ? const SizedBox.shrink()
                  : CuePanel(
                      key: ValueKey(data.cue),
                      text: data.cue!,
                      opacity: panelOpacity,
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Flat white panel with a hairline border and square corners: the basic
/// building block of the HUD.
class HudPanel extends StatelessWidget {
  const HudPanel({
    super.key,
    required this.child,
    this.opacity = 0.92,
    this.padding = const EdgeInsets.all(KkSpace.m),
    this.marker,
  });

  final Widget child;
  final double opacity;
  final EdgeInsets padding;

  /// Optional coloured bar on the left edge.
  final Color? marker;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: KkColors.surface.withValues(alpha: opacity),
        border: Border(
          left: marker == null
              ? const BorderSide(color: KkColors.line)
              : BorderSide(color: marker!, width: KkLine.marker),
          top: const BorderSide(color: KkColors.line),
          right: const BorderSide(color: KkColors.line),
          bottom: const BorderSide(color: KkColors.line),
        ),
      ),
      padding: padding,
      child: child,
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;

  @override
  Widget build(BuildContext context) =>
      Text(text.toUpperCase(), style: KkType.label);
}

class _IntervalPanel extends StatelessWidget {
  const _IntervalPanel({required this.data, required this.opacity});
  final TrainingHudData data;
  final double opacity;

  @override
  Widget build(BuildContext context) {
    final zone = PowerZone.of(data.targetPower / data.ftp);
    return HudPanel(
      opacity: opacity,
      marker: zone.color,
      padding: const EdgeInsets.fromLTRB(
        KkSpace.m,
        KkSpace.m,
        KkSpace.l,
        KkSpace.m,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 220, maxWidth: 320),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [_Label('Intervall · ${zone.short}')],
            ),
            const SizedBox(height: KkSpace.xs),
            Text(
              data.intervalName,
              style: KkType.body.copyWith(fontWeight: FontWeight.w600),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: KkSpace.s),
            Text(formatClock(data.intervalRemaining), style: KkType.metricL),
            if (data.nextIntervalName != null) ...[
              const SizedBox(height: KkSpace.s),
              Text(
                'Danach: ${data.nextIntervalName}'
                '${data.nextTargetPower != null ? ' · ${data.nextTargetPower} W' : ''}',
                style: KkType.body.copyWith(
                  color: KkColors.inkMuted,
                  fontSize: 13,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _TotalPanel extends StatelessWidget {
  const _TotalPanel({required this.data, required this.opacity});
  final TrainingHudData data;
  final double opacity;

  @override
  Widget build(BuildContext context) {
    return HudPanel(
      opacity: opacity,
      child: SizedBox(
        width: 220,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    data.workoutName,
                    style: KkType.body.copyWith(fontWeight: FontWeight.w600),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (data.paused)
                  Container(
                    color: KkColors.ink,
                    padding: const EdgeInsets.symmetric(
                      horizontal: KkSpace.s,
                      vertical: 2,
                    ),
                    child: Text(
                      'PAUSE',
                      style: KkType.label.copyWith(color: KkColors.surface),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: KkSpace.s),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: _SmallMetric(
                    label: 'Gefahren',
                    value: formatClock(data.elapsed),
                  ),
                ),
                Expanded(
                  child: _SmallMetric(
                    label: 'Rest',
                    value: formatClock(data.remaining),
                  ),
                ),
              ],
            ),
            const SizedBox(height: KkSpace.s),
            _Bar(value: data.progress),
          ],
        ),
      ),
    );
  }
}

class _SmallMetric extends StatelessWidget {
  const _SmallMetric({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Label(label),
        const SizedBox(height: 2),
        Text(value, style: KkType.metricM),
      ],
    );
  }
}

/// Square progress bar: sunken track, accent fill.
class _Bar extends StatelessWidget {
  const _Bar({required this.value});
  final double value;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 4,
      child: Stack(
        fit: StackFit.expand,
        children: [
          const ColoredBox(color: KkColors.sunken),
          FractionallySizedBox(
            alignment: Alignment.centerLeft,
            widthFactor: value,
            child: const ColoredBox(color: KkColors.accent),
          ),
        ],
      ),
    );
  }
}

class _BottomBand extends StatelessWidget {
  const _BottomBand({required this.data, required this.opacity});
  final TrainingHudData data;
  final double opacity;

  static const double height = 120;

  @override
  Widget build(BuildContext context) {
    return HudPanel(
      opacity: opacity,
      padding: EdgeInsets.zero,
      child: SizedBox(
        height: height - 2,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _PowerTile(data: data),
            const VerticalDivider(width: 1, color: KkColors.line),
            _MetricTile(
              label: 'Puls',
              value: data.heartRate?.toString(),
              unit: 'bpm',
            ),
            const VerticalDivider(width: 1, color: KkColors.line),
            _MetricTile(
              label: 'Trittfrequenz',
              value: data.cadence?.round().toString(),
              unit: 'rpm',
            ),
            const VerticalDivider(width: 1, color: KkColors.line),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  KkSpace.m,
                  KkSpace.m,
                  KkSpace.m,
                  0,
                ),
                child: WorkoutProfile(
                  segments: data.segments,
                  progress: data.progress,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PowerTile extends StatelessWidget {
  const _PowerTile({required this.data});
  final TrainingHudData data;

  @override
  Widget build(BuildContext context) {
    final zone = PowerZone.of(data.targetPower / data.ftp);
    return SizedBox(
      width: 260,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(height: KkLine.marker, color: zone.color),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                KkSpace.l,
                KkSpace.s,
                KkSpace.l,
                KkSpace.m,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const _Label('Leistung'),
                  _FitRow(
                    children: [
                      Text(
                        data.power?.toString() ?? '–',
                        style: KkType.metricXL,
                      ),
                      const SizedBox(width: KkSpace.xs),
                      const Text('W', style: KkType.unit),
                      const SizedBox(width: KkSpace.xl),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          const _Label('Ziel'),
                          Text(
                            '${data.targetPower}',
                            style: KkType.metricM.copyWith(
                              color: KkColors.accent,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({
    required this.label,
    required this.value,
    required this.unit,
  });
  final String label;
  final String? value;
  final String unit;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 168,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          KkSpace.l,
          KkSpace.s + KkLine.marker,
          KkSpace.l,
          KkSpace.m,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            _Label(label),
            _FitRow(
              children: [
                Text(value ?? '–', style: KkType.metricL),
                const SizedBox(width: KkSpace.xs),
                Text(unit, style: KkType.unit),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Coach text. Orange marker on the left edge so it reads as "new
/// information" without a coloured background.
class CuePanel extends StatelessWidget {
  const CuePanel({super.key, required this.text, this.opacity = 0.92});
  final String text;
  final double opacity;

  @override
  Widget build(BuildContext context) {
    return HudPanel(
      opacity: opacity,
      marker: KkColors.accent,
      padding: const EdgeInsets.fromLTRB(
        KkSpace.l,
        KkSpace.m,
        KkSpace.l,
        KkSpace.m,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 320),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            _Label('Coach'),
            const SizedBox(height: KkSpace.xs),
            Text(text, style: KkType.cue),
          ],
        ),
      ),
    );
  }
}

/// A baseline-aligned row of value + unit that shrinks instead of
/// overflowing when a value gets unexpectedly wide.
class _FitRow extends StatelessWidget {
  const _FitRow({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    alignment: Alignment.bottomLeft,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: children,
    ),
  );
}
