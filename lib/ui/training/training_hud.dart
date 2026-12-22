import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../theme/tokens.dart';
import 'hud_data.dart';
import 'hud_layout.dart';
import 'workout_profile.dart';

/// The in-ride overlay: separate tiles that keep the middle of the screen
/// free for a video playing behind the app. By default:
///
///  * top left: current interval and its countdown, plus what comes next
///  * top centre: [controls], if given
///  * top right: total time and progress
///  * bottom row: power/target, heart rate, cadence and the workout profile
///  * above the bottom row on the left: the coach cue, only while one is
///    active
///
/// With a [layout] the rider can drag every tile somewhere else and scale
/// them all; the layout remembers that. Without one the tiles stay at their
/// default places (design previews).
///
/// The HUD paints no background of its own; put it in a [Stack] above the
/// video (or pass [background]).
class TrainingHud extends StatefulWidget {
  const TrainingHud({
    super.key,
    required this.data,
    this.background,
    this.panelOpacity = HudLayout.defaultOpacity,
    this.layout,
    this.controls,
    this.center,
    this.onTileRects,
    this.autoHideControls = false,
    this.tiles,
  });

  final TrainingHudData data;

  /// Replaces some of the tiles, for rides that are no workout, or adds
  /// [HudTile.route].
  final Map<HudTile, Widget> Function(HudStyle style, double opacity)? tiles;
  final Widget? background;

  /// Opacity of the white panels, 0..1, when there is no [layout].
  final double panelOpacity;

  /// Movable tiles, size and opacity. Null: fixed default layout.
  final HudLayout? layout;

  /// Buttons for the ride, shown as their own tile.
  final Widget? controls;

  /// Shown in the middle of the screen (the start card).
  final Widget? center;

  /// Called after layout with where the visible tiles are, in the HUD's
  /// coordinates. Overlay mode uses it to let clicks through elsewhere.
  final ValueChanged<List<Rect>>? onTileRects;

  /// Hides [controls] until the mouse comes to the top edge of the screen
  /// or to the place where the bar sits (it can be moved anywhere).
  final bool autoHideControls;

  /// Height of the strip along the top edge that brings the controls up.
  static const double revealStrip = 6;

  /// How long the controls stay after the mouse has left them.
  static const Duration hideDelay = Duration(milliseconds: 1500);

  @override
  State<TrainingHud> createState() => _TrainingHudState();
}

class _TrainingHudState extends State<TrainingHud> {
  /// Used when the widget has no layout of its own.
  final HudLayout _fixed = HudLayout();
  List<Rect>? _reported;

  bool _controlsShown = false;
  Timer? _hideTimer;

  HudLayout get _layout => widget.layout ?? _fixed;

  bool get _controlsVisible => !widget.autoHideControls || _controlsShown;

  void _showControls() {
    _hideTimer?.cancel();
    if (!_controlsShown) setState(() => _controlsShown = true);
  }

  void _hideControlsSoon() {
    _hideTimer?.cancel();
    _hideTimer = Timer(TrainingHud.hideDelay, () {
      if (mounted) setState(() => _controlsShown = false);
    });
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _fixed.dispose();
    super.dispose();
  }

  void _report() {
    final cb = widget.onTileRects;
    if (cb == null || !mounted) return;
    final rects = [
      for (final r in _layout.rects.values)
        if (!r.isEmpty) r,
      // The strip that brings the hidden controls up has to see the mouse,
      // also in see-through overlay mode. The hidden bar itself stays in
      // the list, so the mouse can find it where it was moved to.
      if (widget.autoHideControls && widget.controls != null)
        Rect.fromLTWH(0, 0, _layout.area.width, TrainingHud.revealStrip),
    ];
    if (_reported != null && listEquals(rects, _reported)) return;
    _reported = rects;
    cb(rects);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.layout == null) return _build(context);
    return ListenableBuilder(
      listenable: widget.layout!,
      builder: (context, _) => _build(context),
    );
  }

  Widget _build(BuildContext context) {
    final layout = _layout;
    final movable = widget.layout != null;
    final opacity = movable ? layout.opacity : widget.panelOpacity;
    final minimal = layout.style == HudStyle.minimal;
    final data = widget.data;
    if (widget.onTileRects != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _report());
    }

    // Only the information scales; buttons keep their size.
    Widget tile(HudTile id, Widget child) => LayoutId(
      id: id,
      child: Transform.scale(
        scale: id.scales ? layout.scale : 1,
        alignment: Alignment.topLeft,
        child: movable && id.movable && id != HudTile.controls
            ? HudDragArea(layout: layout, tile: id, child: child)
            : child,
      ),
    );

    return DefaultTextStyle(
      style: KkType.body,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ?widget.background,
          CustomMultiChildLayout(
            delegate: _HudLayoutDelegate(layout),
            children: [
              for (final MapEntry(:key, :value) in {
                ...minimal
                    ? _minimalTiles(data, opacity)
                    : _panelTiles(data, opacity),
                ...?widget.tiles?.call(layout.style, opacity),
              }.entries)
                tile(key, value),
              if (widget.controls != null)
                tile(
                  HudTile.controls,
                  widget.autoHideControls
                      ? MouseRegion(
                          onEnter: (_) => _showControls(),
                          onHover: (_) => _showControls(),
                          onExit: (_) => _hideControlsSoon(),
                          child: AnimatedOpacity(
                            opacity: _controlsVisible ? 1 : 0,
                            duration: const Duration(milliseconds: 150),
                            child: IgnorePointer(
                              ignoring: !_controlsVisible,
                              child: widget.controls,
                            ),
                          ),
                        )
                      : widget.controls!,
                ),
              if (widget.center != null) tile(HudTile.start, widget.center!),
            ],
          ),
          if (widget.autoHideControls && widget.controls != null)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: TrainingHud.revealStrip,
              child: MouseRegion(
                onEnter: (_) => _showControls(),
                onExit: (_) => _hideControlsSoon(),
                child: const SizedBox.expand(),
              ),
            ),
        ],
      ),
    );
  }
}

/// The panels of [HudStyle.tiles].
Map<HudTile, Widget> _panelTiles(TrainingHudData data, double opacity) => {
  HudTile.interval: _IntervalPanel(data: data, opacity: opacity),
  HudTile.total: _TotalPanel(data: data, opacity: opacity),
  HudTile.power: HudPanel(
    opacity: opacity,
    padding: EdgeInsets.zero,
    child: SizedBox(
      height: _bandHeight,
      child: _PowerTile(data: data),
    ),
  ),
  HudTile.heartRate: HudPanel(
    opacity: opacity,
    padding: EdgeInsets.zero,
    child: SizedBox(
      height: _bandHeight,
      child: _MetricTile(
        label: 'Puls',
        trace: const TraceKey.heartRate(),
        value: data.heartRate?.toString(),
        unit: 'bpm',
      ),
    ),
  ),
  HudTile.cadence: HudPanel(
    opacity: opacity,
    padding: EdgeInsets.zero,
    child: SizedBox(
      height: _bandHeight,
      child: _MetricTile(
        label: 'Trittfrequenz',
        value: data.cadence?.round().toString(),
        unit: 'rpm',
      ),
    ),
  ),
  HudTile.profile: HudPanel(
    opacity: opacity,
    padding: const EdgeInsets.fromLTRB(KkSpace.m, KkSpace.m, KkSpace.m, 0),
    child: SizedBox(
      height: _bandHeight - KkSpace.m,
      child: WorkoutProfile(
        segments: data.segments,
        progress: data.progress,
        trace: data.trace,
        ftp: data.ftp,
      ),
    ),
  ),
  HudTile.cue: AnimatedSwitcher(
    duration: const Duration(milliseconds: 200),
    child: data.cue == null
        ? const SizedBox.shrink()
        : CuePanel(key: ValueKey(data.cue), text: data.cue!, opacity: opacity),
  ),
};

/// The pieces of [HudStyle.minimal]: only the numbers on a small backing,
/// and a flat profile strip. No labels except where a number alone would be
/// ambiguous.
Map<HudTile, Widget> _minimalTiles(TrainingHudData data, double opacity) {
  final zone = PowerZone.of(data.targetPower / data.ftp);
  final free = data.targetPower == 0;
  Widget pill(Widget child, {Color? marker}) => HudPanel(
    opacity: opacity,
    marker: marker,
    padding: const EdgeInsets.symmetric(
      horizontal: KkSpace.m,
      vertical: KkSpace.xs,
    ),
    child: child,
  );
  Widget number(
    String value,
    String unit, {
    IconData? icon,
    Color? iconColor,
  }) => Row(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.baseline,
    textBaseline: TextBaseline.alphabetic,
    children: [
      if (icon != null) ...[
        Icon(icon, size: 14, color: iconColor ?? KkColors.inkMuted),
        const SizedBox(width: KkSpace.xs),
      ],
      Text(value, style: KkType.metricM),
      const SizedBox(width: 2),
      Text(unit, style: KkType.unit),
    ],
  );
  return {
    HudTile.interval: pill(
      marker: zone.color,
      Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 200),
            child: Text(
              data.intervalName,
              style: KkType.body.copyWith(color: KkColors.inkMuted),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: KkSpace.s),
          Text(formatClock(data.intervalRemaining), style: KkType.metricM),
        ],
      ),
    ),
    HudTile.total: pill(
      Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Text(data.paused ? 'PAUSE · REST' : 'REST', style: KkType.label),
          const SizedBox(width: KkSpace.s),
          Text(formatClock(data.remaining), style: KkType.metricM),
        ],
      ),
    ),
    HudTile.power: pill(
      marker: zone.color,
      Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Text(data.power?.toString() ?? '–', style: KkType.metricL),
          const SizedBox(width: 2),
          const Text('W', style: KkType.unit),
          const SizedBox(width: KkSpace.s),
          Text(
            free ? 'frei' : '/ ${data.targetPower}',
            style: KkType.metricM.copyWith(color: KkColors.accent),
          ),
        ],
      ),
    ),
    HudTile.heartRate: pill(
      number(
        data.heartRate?.toString() ?? '–',
        'bpm',
        icon: Icons.favorite,
        // Same colour as the heart rate line in the profile strip.
        iconColor: KkColors.heartRateTrace,
      ),
    ),
    HudTile.cadence: pill(
      number(
        data.cadence?.round().toString() ?? '–',
        'rpm',
        icon: Icons.autorenew,
      ),
    ),
    HudTile.profile: HudPanel(
      opacity: opacity,
      padding: const EdgeInsets.fromLTRB(KkSpace.s, KkSpace.xs, KkSpace.s, 0),
      child: SizedBox(
        height: _stripHeight,
        child: WorkoutProfile(
          segments: data.segments,
          progress: data.progress,
          showFtpLine: false,
          trace: data.trace,
          ftp: data.ftp,
        ),
      ),
    ),
    HudTile.cue: AnimatedSwitcher(
      duration: const Duration(milliseconds: 200),
      child: data.cue == null
          ? const SizedBox.shrink()
          : HudPanel(
              key: ValueKey(data.cue),
              opacity: opacity,
              marker: KkColors.accent,
              padding: const EdgeInsets.symmetric(
                horizontal: KkSpace.m,
                vertical: KkSpace.s,
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: Text(
                  data.cue!,
                  style: KkType.body.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
            ),
    ),
  };
}

/// Height of the flat profile strip in [HudStyle.minimal].
const double _stripHeight = 32;
const double hudStripHeight = _stripHeight;

/// Inner height of the bottom-row tiles (without their border).
const double _bandHeight = 118;
const double hudBandHeight = _bandHeight;

/// Puts the tiles at their saved places, or the default ones, keeps them on
/// screen and records where they ended up in [HudLayout.rects].
class _HudLayoutDelegate extends MultiChildLayoutDelegate {
  _HudLayoutDelegate(this.layout);

  final HudLayout layout;

  @override
  void performLayout(Size size) {
    final s = layout.scale;
    double f(HudTile t) => t.scales ? s : 1;
    final sizes = <HudTile, Size>{};
    Size measure(HudTile t, BoxConstraints c) =>
        sizes[t] = layoutChild(t, c) * f(t);

    for (final t in [
      HudTile.interval,
      HudTile.total,
      HudTile.power,
      HudTile.heartRate,
      HudTile.cadence,
      HudTile.cue,
      HudTile.route,
      HudTile.controls,
      HudTile.start,
    ]) {
      if (hasChild(t)) {
        measure(t, BoxConstraints.loose(size / f(t)));
      }
    }
    final defaults = layout.style == HudStyle.minimal
        ? _minimalDefaults(size, sizes, measure, s)
        : _panelDefaults(size, sizes, measure, s);
    if (sizes.containsKey(HudTile.route)) {
      // Under the interval; the right edge has the credit of the map.
      final above = defaults[HudTile.interval]!;
      defaults[HudTile.route] =
          above + Offset(0, sizes[HudTile.interval]!.height + KkSpace.s * s);
    }
    if (sizes[HudTile.controls] case final c?) {
      defaults[HudTile.controls] = Offset(
        (size.width - c.width) / 2,
        KkSpace.l,
      );
    }
    if (sizes[HudTile.start] case final c?) {
      defaults[HudTile.start] = Offset(
        (size.width - c.width) / 2,
        (size.height - c.height) / 2,
      );
    }

    layout.area = size;
    layout.rects.clear();
    for (final MapEntry(key: t, value: tileSize) in sizes.entries) {
      final saved = layout.positionOf(t);
      var p = saved == null
          ? defaults[t]!
          : Offset(saved.dx * size.width, saved.dy * size.height);
      p = Offset(
        p.dx.clamp(0.0, (size.width - tileSize.width).clamp(0.0, size.width)),
        p.dy.clamp(
          0.0,
          (size.height - tileSize.height).clamp(0.0, size.height),
        ),
      );
      positionChild(t, p);
      layout.rects[t] = p & tileSize;
    }
  }

  @override
  bool shouldRelayout(_HudLayoutDelegate oldDelegate) => true;

  /// [HudStyle.tiles]: panels on the edges, a bottom row of power, heart
  /// rate, cadence and a profile that fills the rest of the row.
  Map<HudTile, Offset> _panelDefaults(
    Size size,
    Map<HudTile, Size> sizes,
    Size Function(HudTile, BoxConstraints) measure,
    double s,
  ) {
    const gap = KkSpace.s;
    final edge = KkSpace.l * s;
    final rowWidth = [
      HudTile.power,
      HudTile.heartRate,
      HudTile.cadence,
    ].fold(0.0, (w, t) => w + sizes[t]!.width + gap * s);
    final profileWidth = ((size.width - 2 * edge - rowWidth) / s).clamp(
      240.0,
      size.width / s,
    );
    measure(
      HudTile.profile,
      BoxConstraints.tightFor(width: profileWidth)
          .enforce(BoxConstraints.loose(size / s)),
    );
    final defaults = <HudTile, Offset>{};
    final bottom = size.height - edge;
    defaults[HudTile.interval] = Offset(edge, edge);
    defaults[HudTile.total] = Offset(
      size.width - edge - sizes[HudTile.total]!.width,
      edge,
    );
    var x = edge;
    for (final t in [
      HudTile.power,
      HudTile.heartRate,
      HudTile.cadence,
      HudTile.profile,
    ]) {
      defaults[t] = Offset(x, bottom - sizes[t]!.height);
      x += sizes[t]!.width + gap * s;
    }
    defaults[HudTile.cue] = Offset(
      edge,
      defaults[HudTile.power]!.dy - gap * s - sizes[HudTile.cue]!.height,
    );
    return defaults;
  }

  /// [HudStyle.minimal]: small number badges in the corners and just above
  /// a flat profile strip that spans the bottom edge.
  Map<HudTile, Offset> _minimalDefaults(
    Size size,
    Map<HudTile, Size> sizes,
    Size Function(HudTile, BoxConstraints) measure,
    double s,
  ) {
    final gap = KkSpace.s * s;
    final edge = KkSpace.m * s;
    measure(
      HudTile.profile,
      BoxConstraints.tightFor(
        width: ((size.width - 2 * edge) / s).clamp(0.0, size.width / s),
      ).enforce(BoxConstraints.loose(size / s)),
    );
    final defaults = <HudTile, Offset>{};
    defaults[HudTile.interval] = Offset(edge, edge);
    defaults[HudTile.total] = Offset(
      size.width - edge - sizes[HudTile.total]!.width,
      edge,
    );
    final profileTop = size.height - edge - sizes[HudTile.profile]!.height;
    defaults[HudTile.profile] = Offset(edge, profileTop);
    final rowHeight = [
      HudTile.power,
      HudTile.heartRate,
      HudTile.cadence,
    ].fold(0.0, (h, t) => h > sizes[t]!.height ? h : sizes[t]!.height);
    final rowTop = profileTop - gap - rowHeight;
    var x = edge;
    for (final t in [HudTile.power, HudTile.heartRate, HudTile.cadence]) {
      // Bottom-aligned, so the badges sit on one line.
      defaults[t] = Offset(x, rowTop + rowHeight - sizes[t]!.height);
      x += sizes[t]!.width + gap;
    }
    defaults[HudTile.cue] = Offset(
      edge,
      rowTop - gap - sizes[HudTile.cue]!.height,
    );
    return defaults;
  }
}

/// Lets the rider drag [tile] by this area. Put it around a whole tile, or
/// around a handle inside one (the control bar, whose buttons and slider
/// need the mouse themselves).
class HudDragArea extends StatelessWidget {
  const HudDragArea({
    super.key,
    required this.layout,
    required this.tile,
    required this.child,
  });

  final HudLayout layout;
  final HudTile tile;
  final Widget child;

  @override
  Widget build(BuildContext context) => MouseRegion(
    cursor: SystemMouseCursors.move,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      // The tile is scaled; the delta arrives in its unscaled coordinates.
      onPanUpdate: (d) =>
          layout.moveBy(tile, d.delta * (tile.scales ? layout.scale : 1)),
      onPanEnd: (_) => layout.commit(),
      onPanCancel: layout.commit,
      child: child,
    ),
  );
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
                  const _TraceLabel('Leistung', TraceKey.power()),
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
    this.trace,
  });
  final String label;
  final String? value;
  final String unit;

  /// Key of this value's line in the profile.
  final Widget? trace;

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
            trace == null ? _Label(label) : _TraceLabel(label, trace!),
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

/// A label with the key of its line in the workout profile.
class _TraceLabel extends StatelessWidget {
  const _TraceLabel(this.text, this.traceKey);
  final String text;
  final Widget traceKey;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      _Label(text),
      const SizedBox(width: KkSpace.s),
      traceKey,
    ],
  );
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
