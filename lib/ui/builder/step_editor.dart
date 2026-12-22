import 'package:material_ui/material_ui.dart';

import '../../builder/workout_draft.dart';
import '../../theme/tokens.dart';
import '../../workouts/workout.dart';
import 'draft_fields.dart';

String kindLabel(SegmentKind k) => switch (k) {
  SegmentKind.warmup => 'Aufwärmen',
  SegmentKind.work => 'Intervall',
  SegmentKind.recovery => 'Erholung',
  SegmentKind.cooldown => 'Ausfahren',
  SegmentKind.free => 'Freie Fahrt',
};

int _percent(double fraction) => (fraction * 100).round();

/// Zeile eines Schritts, aufgeklappt mit allen Eingabefeldern.
class StepTile extends StatelessWidget {
  const StepTile({
    super.key,
    required this.step,
    required this.ftp,
    required this.open,
    required this.onToggle,
    required this.onChanged,
    this.leading,
    this.actions = const [],
  });

  final DraftStep step;
  final int ftp;
  final bool open;
  final VoidCallback onToggle;
  final ValueChanged<DraftStep> onChanged;
  final Widget? leading;
  final List<Widget> actions;

  String get _power {
    final s = step;
    if (s.isFree) return 'ohne Vorgabe';
    String watts(double f) => '${(f * ftp).round()}';
    return s.isRamp
        ? '${_percent(s.powerStart)} → ${_percent(s.powerEnd)} % '
              '(${watts(s.powerStart)} → ${watts(s.powerEnd)} W)'
        : '${_percent(s.powerStart)} % (${watts(s.powerStart)} W)';
  }

  @override
  Widget build(BuildContext context) {
    final s = step;
    final cues = s.cues.where((c) => c.text.trim().isNotEmpty).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: onToggle,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: KkSpace.xs),
            child: Row(
              children: [
                ?leading,
                Container(
                  width: KkLine.marker,
                  height: 32,
                  color: s.isFree
                      ? KkColors.line
                      : PowerZone.of((s.powerStart + s.powerEnd) / 2).color,
                ),
                const SizedBox(width: KkSpace.m),
                Expanded(
                  child: Wrap(
                    spacing: KkSpace.m,
                    children: [
                      Text(
                        '${formatClock(Duration(seconds: s.durationSec))} '
                        '${kindLabel(s.kind)}',
                        style: KkType.body.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(_power, style: KkType.body),
                      if (s.cadence != null)
                        Text('${s.cadence} rpm', style: KkType.body),
                      if (cues > 0)
                        Text(
                          cues == 1 ? '1 Hinweis' : '$cues Hinweise',
                          style: KkType.body.copyWith(color: KkColors.inkMuted),
                        ),
                    ],
                  ),
                ),
                ...actions,
                Icon(open ? Icons.expand_less : Icons.expand_more),
                const SizedBox(width: KkSpace.m),
              ],
            ),
          ),
        ),
        if (open)
          Padding(
            padding: const EdgeInsets.all(KkSpace.l),
            child: _StepForm(step: s, ftp: ftp, onChanged: onChanged),
          ),
      ],
    );
  }
}

class _StepForm extends StatefulWidget {
  const _StepForm({
    required this.step,
    required this.ftp,
    required this.onChanged,
  });

  final DraftStep step;
  final int ftp;
  final ValueChanged<DraftStep> onChanged;

  @override
  State<_StepForm> createState() => _StepFormState();
}

class _StepFormState extends State<_StepForm> {
  /// Bleibt an, auch wenn Start und Ende gerade gleich sind.
  late bool _ramp = widget.step.isRamp;

  DraftStep get s => widget.step;

  void _cue(int i, DraftCue? c) => widget.onChanged(
    s.copyWith(
      cues: [
        for (final (k, x) in s.cues.indexed)
          if (k != i) x else ?c,
      ],
    ),
  );

  Widget _powerField(String label, double value, ValueChanged<double> set) =>
      StepperField<int>(
        key: ValueKey(label),
        label: label,
        value: _percent(value),
        min: _percent(DraftLimits.minPower),
        max: _percent(DraftLimits.maxPower),
        step: (v, d) => v! + d,
        format: (v) => '$v',
        parse: (t) => int.tryParse(t.replaceAll('%', '').trim()),
        suffix: '%',
        helper: '${(value * widget.ftp).round()} W',
        onChanged: (v) => set(v / 100),
      );

  static int _stepDuration(int? v, int dir) {
    // Kurze Schritte feiner verstellen als lange.
    final by = v! + (dir < 0 ? -1 : 0) < 60 ? 5 : 30;
    return ((v / by).round() + dir) * by;
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: KkSpace.m,
          runSpacing: KkSpace.m,
          children: [
            SizedBox(
              width: 170,
              child: InputDecorator(
                decoration: const InputDecoration(labelText: 'Art'),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<SegmentKind>(
                    isDense: true,
                    isExpanded: true,
                    value: s.kind,
                    items: [
                      for (final k in SegmentKind.values)
                        DropdownMenuItem(value: k, child: Text(kindLabel(k))),
                    ],
                    onChanged: (k) => widget.onChanged(s.copyWith(kind: k)),
                  ),
                ),
              ),
            ),
            StepperField<int>(
              key: const ValueKey('Dauer'),
              label: 'Dauer',
              value: s.durationSec,
              min: DraftLimits.minStepSec,
              max: DraftLimits.maxStepSec,
              step: _stepDuration,
              format: (v) => formatClock(Duration(seconds: v)),
              parse: parseDuration,
              helper: '8 = 8 min, 45s = 45 Sek.',
              onChanged: (v) => widget.onChanged(s.copyWith(durationSec: v)),
            ),
            if (!s.isFree) ...[
              _powerField(
                _ramp ? 'Leistung von' : 'Leistung',
                s.powerStart,
                (v) => widget.onChanged(
                  s.copyWith(powerStart: v, powerEnd: _ramp ? null : v),
                ),
              ),
              if (_ramp)
                _powerField(
                  'Leistung bis',
                  s.powerEnd,
                  (v) => widget.onChanged(s.copyWith(powerEnd: v)),
                ),
              ChoiceChip(
                label: const Text('Rampe'),
                selected: _ramp,
                onSelected: (on) {
                  setState(() => _ramp = on);
                  if (!on) {
                    widget.onChanged(s.copyWith(powerEnd: s.powerStart));
                  }
                },
              ),
            ],
            StepperField<int>(
              key: const ValueKey('Trittfrequenz'),
              label: 'Trittfrequenz',
              width: 220,
              value: s.cadence,
              min: DraftLimits.minCadence,
              max: DraftLimits.maxCadence,
              step: (v, d) => v == null ? 90 : v + d,
              format: (v) => '$v',
              parse: (t) => int.tryParse(t.trim()),
              suffix: 'rpm',
              helper: 'leer = keine Empfehlung',
              onCleared: () =>
                  widget.onChanged(s.copyWith(cadence: () => null)),
              onChanged: (v) => widget.onChanged(s.copyWith(cadence: () => v)),
            ),
          ],
        ),
        for (final (i, c) in s.cues.indexed)
          Padding(
            padding: const EdgeInsets.only(top: KkSpace.m),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                StepperField<int>(
                  key: ValueKey('cue-at-$i'),
                  label: 'Hinweis nach',
                  value: c.offsetSec,
                  min: 0,
                  max: DraftLimits.maxStepSec,
                  step: (v, d) => v! + 10 * d,
                  format: (v) => formatClock(Duration(seconds: v)),
                  parse: parseDuration,
                  helper: c.offsetSec >= s.durationSec
                      ? 'Schritt ist kürzer: kommt am Ende'
                      : 'Min:Sek ab Schrittbeginn',
                  onChanged: (v) => _cue(i, c.copyWith(offsetSec: v)),
                ),
                const SizedBox(width: KkSpace.m),
                Expanded(
                  child: DraftTextField(
                    key: ValueKey('cue-text-$i'),
                    label: 'Text während der Fahrt',
                    hint: 'z. B. Locker in den Schultern bleiben!',
                    value: c.text,
                    maxLines: 3,
                    minLines: 1,
                    maxLength: 200,
                    onChanged: (t) => _cue(i, c.copyWith(text: t)),
                  ),
                ),
                IconButton(
                  tooltip: 'Hinweis löschen',
                  icon: const Icon(Icons.close, size: 20),
                  onPressed: () => _cue(i, null),
                ),
              ],
            ),
          ),
        const SizedBox(height: KkSpace.s),
        TextButton.icon(
          icon: const Icon(Icons.add_comment_outlined, size: 18),
          label: const Text('Hinweis hinzufügen'),
          onPressed: () =>
              widget.onChanged(s.copyWith(cues: [...s.cues, const DraftCue()])),
        ),
      ],
    );
  }
}
