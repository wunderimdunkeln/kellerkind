import 'package:material_ui/material_ui.dart';

import '../../player/workout_player.dart' show PlayerState;
import '../../routes/route_cues.dart';
import '../../routes/route_player.dart';
import '../../routes/workout_route.dart';
import '../../theme/tokens.dart';
import '../training/hud_data.dart';
import '../training/hud_layout.dart';
import '../training/training_hud.dart';
import 'route_elevation.dart';

/// `28,4`
String formatSpeed(double metersPerSecond) =>
    (metersPerSecond * 3.6).toStringAsFixed(1).replaceAll('.', ',');

/// The values workouts and routes have in common, for [TrainingHud]. The
/// tiles about targets and intervals are replaced by [routeTiles].
TrainingHudData routeHudData(
  RoutePlayer p, {
  int? power,
  int? heartRate,
  double? cadence,
}) => TrainingHudData(
  workoutName: p.route.name,
  ftp: p.ftp,
  segments: const [],
  elapsed: Duration(seconds: p.elapsed.floor()),
  intervalName: '',
  intervalRemaining: Duration.zero,
  targetPower: 0,
  power: power,
  heartRate: heartRate,
  cadence: cadence,
  cue: p.connectionLost
      ? (p.trainerBack
            ? 'Trainer wieder verbunden. Lostreten oder Start drücken, '
                  'dann geht es weiter.'
            : 'Verbindung zum Trainer verloren, Fahrt pausiert. '
                  'Ich verbinde neu …')
      : routeCueAt(p.route, p.distance),
  paused: p.state == PlayerState.paused,
);

/// One line about the climbs: how far to the top, or when the next starts.
String climbOutlook(RoutePlayer p) {
  final climb = p.route.climbAt(p.distance);
  if (climb != null) {
    return 'Noch ${formatDistance(climb.endM - p.distance)} bis oben';
  }
  final next = p.route.nextClimb(p.distance);
  if (next == null) return 'Kein Anstieg mehr';
  return 'Anstieg in ${formatDistance(next.startM - p.distance)}: '
      '${formatDistance(next.lengthM)} mit ${formatGrade(next.grade)}';
}

Map<HudTile, Widget> routeTiles(
  RoutePlayer p,
  TrainingHudData data,
  HudStyle style,
  double opacity,
) => style == HudStyle.minimal
    ? _minimal(p, data, opacity)
    : _panels(p, data, opacity);

Map<HudTile, Widget> _panels(
  RoutePlayer p,
  TrainingHudData data,
  double opacity,
) {
  final zone = gradeZone(p.grade);
  final strong = KkType.body.copyWith(fontWeight: FontWeight.w600);
  return {
    HudTile.interval: HudPanel(
      opacity: opacity,
      marker: zone.color,
      child: SizedBox(
        width: 270,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const _Label('Steigung'),
            const SizedBox(height: KkSpace.xs),
            Text(formatGrade(p.grade), style: KkType.metricL),
            const SizedBox(height: KkSpace.s),
            Text(
              climbOutlook(p),
              style: KkType.body.copyWith(
                color: KkColors.inkMuted,
                fontSize: 13,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    ),
    HudTile.total: HudPanel(
      opacity: opacity,
      child: SizedBox(
        width: 250,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    data.workoutName,
                    style: strong,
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
              children: [
                _Small('Gefahren', formatDistance(p.distance)),
                _Small('Rest', formatDistance(p.remaining)),
              ],
            ),
            const SizedBox(height: KkSpace.s),
            Row(
              children: [
                _Small('Zeit', formatClock(data.elapsed)),
                _Small('Höhenmeter', '${p.climbed.round()} m'),
              ],
            ),
          ],
        ),
      ),
    ),
    HudTile.power: HudPanel(
      opacity: opacity,
      padding: const EdgeInsets.fromLTRB(
        KkSpace.l,
        KkSpace.s + KkLine.marker,
        KkSpace.l,
        KkSpace.m,
      ),
      child: SizedBox(
        width: 260,
        height: hudBandHeight - KkSpace.s - KkLine.marker - KkSpace.m,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              flex: 6,
              child: _Big(
                'Leistung',
                data.power?.toString() ?? '–',
                'W',
                KkType.metricXL,
              ),
            ),
            const SizedBox(width: KkSpace.m),
            Expanded(
              flex: 5,
              child: _Big(
                'Tempo',
                formatSpeed(p.speedMs),
                'km/h',
                KkType.metricM,
              ),
            ),
          ],
        ),
      ),
    ),
    HudTile.profile: HudPanel(
      opacity: opacity,
      padding: const EdgeInsets.fromLTRB(KkSpace.m, KkSpace.m, KkSpace.m, 0),
      child: SizedBox(
        height: hudBandHeight - KkSpace.m,
        child: RouteElevation(route: p.route, progress: p.progress),
      ),
    ),
  };
}

Map<HudTile, Widget> _minimal(
  RoutePlayer p,
  TrainingHudData data,
  double opacity,
) {
  Widget pill(List<Widget> children, {Color? marker}) => HudPanel(
    opacity: opacity,
    marker: marker,
    padding: const EdgeInsets.symmetric(
      horizontal: KkSpace.m,
      vertical: KkSpace.xs,
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: children,
    ),
  );
  const gap = SizedBox(width: KkSpace.s);
  return {
    HudTile.interval: pill(marker: gradeZone(p.grade).color, [
      Text(formatGrade(p.grade), style: KkType.metricM),
      gap,
      Text(
        climbOutlook(p),
        style: KkType.body.copyWith(color: KkColors.inkMuted),
      ),
    ]),
    HudTile.total: pill([
      Text(data.paused ? 'PAUSE · REST' : 'REST', style: KkType.label),
      gap,
      Text(formatDistance(p.remaining), style: KkType.metricM),
    ]),
    HudTile.power: pill([
      Text(data.power?.toString() ?? '–', style: KkType.metricL),
      const SizedBox(width: 2),
      const Text('W', style: KkType.unit),
      const SizedBox(width: KkSpace.m),
      Text(formatSpeed(p.speedMs), style: KkType.metricM),
      const SizedBox(width: 2),
      const Text('km/h', style: KkType.unit),
    ]),
    HudTile.profile: HudPanel(
      opacity: opacity,
      padding: const EdgeInsets.fromLTRB(KkSpace.s, KkSpace.xs, KkSpace.s, 0),
      child: SizedBox(
        height: hudStripHeight,
        child: RouteElevation(route: p.route, progress: p.progress),
      ),
    ),
  };
}

/// Where a workout is on its route, for the small overlay window.
String workoutRouteNote(WorkoutRoute r) =>
    '${formatDistance(r.ridden)}  ·  ${formatSpeed(r.speedMs)} km/h  ·  '
    '${formatGrade(r.grade)}';

/// The tile about the route of a workout. Everything else on the screen is
/// the same as in a workout without one.
Widget workoutRouteTile(WorkoutRoute r, HudStyle style, double opacity) {
  final color = gradeZone(r.grade).color;
  if (style == HudStyle.minimal) {
    return HudPanel(
      opacity: opacity,
      marker: color,
      padding: const EdgeInsets.symmetric(
        horizontal: KkSpace.m,
        vertical: KkSpace.xs,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Text(formatSpeed(r.speedMs), style: KkType.metricM),
          const SizedBox(width: 2),
          const Text('km/h', style: KkType.unit),
          const SizedBox(width: KkSpace.m),
          Text(formatGrade(r.grade), style: KkType.metricM),
          const SizedBox(width: KkSpace.m),
          Text(
            formatDistance(r.ridden),
            style: KkType.body.copyWith(color: KkColors.inkMuted),
          ),
        ],
      ),
    );
  }
  return HudPanel(
    opacity: opacity,
    marker: color,
    child: SizedBox(
      width: 270,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  r.route.name,
                  style: KkType.body.copyWith(fontWeight: FontWeight.w600),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (r.laps > 0) _Label('Runde ${r.laps + 1}'),
            ],
          ),
          const SizedBox(height: KkSpace.s),
          Row(
            children: [
              _Small('km/h', formatSpeed(r.speedMs)),
              _Small('Steigung', formatGrade(r.grade)),
              _Small('Gefahren', formatDistance(r.ridden)),
            ],
          ),
          const SizedBox(height: KkSpace.s),
          SizedBox(
            height: 32,
            child: RouteElevation(route: r.route, progress: r.progress),
          ),
        ],
      ),
    ),
  );
}

class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;

  @override
  Widget build(BuildContext context) =>
      Text(text.toUpperCase(), style: KkType.label, maxLines: 1);
}

class _Small extends StatelessWidget {
  const _Small(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Label(label),
        const SizedBox(height: 2),
        Text(value, style: KkType.metricM),
      ],
    ),
  );
}

/// Label on top, value at the bottom, shrunk if it gets too wide.
class _Big extends StatelessWidget {
  const _Big(this.label, this.value, this.unit, this.style);
  final String label;
  final String value;
  final String unit;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      _Label(label),
      FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(value, style: style),
            const SizedBox(width: KkSpace.xs),
            Text(unit, style: KkType.unit),
          ],
        ),
      ),
    ],
  );
}

/// Everything in one block, for the small overlay window.
class RouteCompactHud extends StatelessWidget {
  const RouteCompactHud({
    super.key,
    required this.player,
    required this.data,
    this.controls,
  });

  final RoutePlayer player;
  final TrainingHudData data;
  final Widget? controls;

  @override
  Widget build(BuildContext context) {
    final p = player;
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
                Container(
                  width: 4,
                  height: 28,
                  color: gradeZone(p.grade).color,
                ),
                const SizedBox(width: KkSpace.s),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const _Label('Steigung'),
                      Text(
                        '${formatGrade(p.grade)}'
                        '${data.paused ? '  ·  Pause' : ''}',
                        style: KkType.metricM,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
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
                _Small('Watt', data.power?.toString() ?? '–'),
                _Small('km/h', formatSpeed(p.speedMs)),
                _Small('Puls', data.heartRate?.toString() ?? '–'),
                _Small('rpm', data.cadence?.round().toString() ?? '–'),
              ],
            ),
            const SizedBox(height: KkSpace.s),
            Expanded(
              child: RouteElevation(route: p.route, progress: p.progress),
            ),
            const SizedBox(height: KkSpace.xs),
            Text(
              data.cue ??
                  '${climbOutlook(p)}  ·  Rest ${formatDistance(p.remaining)}',
              style: KkType.body.copyWith(
                fontWeight: data.cue == null ? null : FontWeight.w600,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}
