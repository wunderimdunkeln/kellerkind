import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../../app_state.dart';
import '../../builder/workout_draft.dart';
import '../../player/hud_mapping.dart';
import '../../theme/tokens.dart';
import '../../workouts/workout.dart';
import '../main_actions.dart';
import '../training/workout_profile.dart';
import 'draft_fields.dart';
import 'proposal_screen.dart';
import 'step_editor.dart';

/// Workout Builder: eigene Workouts zusammenstellen und bearbeiten. Schließt
/// sich beim Speichern mit dem fertigen [Workout].
class WorkoutBuilderScreen extends StatefulWidget {
  const WorkoutBuilderScreen({
    super.key,
    required this.app,
    required this.draft,
    required this.title,
  });

  final AppState app;
  final WorkoutDraft draft;
  final String title;

  /// Neues, leeres Workout.
  static Future<Workout?> create(BuildContext context, AppState app) => _open(
    context,
    app,
    WorkoutDraft.empty(app.customWorkouts.newId()),
    'Workout bauen',
  );

  /// Kopie eines beliebigen Workouts als Vorlage.
  static Future<Workout?> copy(BuildContext context, AppState app, Workout w) {
    final custom = app.customWorkouts;
    final id = custom.newId();
    final own = custom.draftOf(w.id);
    return _open(
      context,
      app,
      // Selbst gebaute behalten ihre Serien.
      own == null
          ? WorkoutDraft.from(w, id: id)
          : WorkoutDraft(
              id: id,
              name: '${own.name} (Kopie)',
              description: own.description,
              category: own.category,
              blocks: own.blocks,
            ),
      'Kopie bearbeiten',
    );
  }

  /// Ein selbst gebautes Workout ändern.
  static Future<Workout?> edit(
    BuildContext context,
    AppState app,
    WorkoutDraft draft,
  ) => _open(context, app, draft, 'Workout bearbeiten');

  static Future<Workout?> _open(
    BuildContext context,
    AppState app,
    WorkoutDraft draft,
    String title,
  ) => Navigator.push(
    context,
    MaterialPageRoute<Workout>(
      builder: (_) =>
          WorkoutBuilderScreen(app: app, draft: draft, title: title),
    ),
  );

  @override
  State<WorkoutBuilderScreen> createState() => _WorkoutBuilderScreenState();
}

class _WorkoutBuilderScreenState extends State<WorkoutBuilderScreen> {
  late WorkoutDraft _draft = widget.draft;
  late Workout _preview = _draft.build();
  late final String _original = jsonEncode(widget.draft.toJson());

  /// Aufgeklappter Schritt (uid).
  int? _open;
  bool _nameMissing = false;
  bool _saving = false;

  bool get _dirty => jsonEncode(_draft.toJson()) != _original;

  void _update(WorkoutDraft d) => setState(() {
    _draft = d;
    _preview = d.build();
    if (d.name.trim().isNotEmpty) _nameMissing = false;
  });

  void _updateBlocks(List<DraftBlock> blocks) =>
      _update(_draft.copyWith(blocks: blocks));

  void _replaceBlock(DraftBlock b) =>
      _updateBlocks([for (final x in _draft.blocks) x.uid == b.uid ? b : x]);

  void _replaceStep(DraftStep s) => _updateBlocks([
    for (final b in _draft.blocks)
      b.steps.any((x) => x.uid == s.uid)
          ? b.copyWith(steps: [for (final x in b.steps) x.uid == s.uid ? s : x])
          : b,
  ]);

  /// Neue Blöcke kommen hinter den aufgeklappten Schritt, sonst vor das
  /// Ausfahren am Ende.
  void _add(DraftBlock block) {
    final blocks = [..._draft.blocks];
    var at = blocks.indexWhere((b) => b.steps.any((s) => s.uid == _open)) + 1;
    if (at == 0) {
      at = blocks.length;
      if (blocks.isNotEmpty &&
          blocks.last.steps.last.kind == SegmentKind.cooldown &&
          block.steps.last.kind != SegmentKind.cooldown) {
        at--;
      }
    }
    blocks.insert(at, block);
    _open = block.steps.first.uid;
    _updateBlocks(blocks);
  }

  void _remove(List<DraftBlock> next, String what) {
    final before = _draft.blocks;
    _updateBlocks(next);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('$what gelöscht'),
          persist: false,
          duration: const Duration(seconds: 8),
          action: SnackBarAction(
            label: 'Rückgängig',
            onPressed: () {
              if (mounted) _updateBlocks(before);
            },
          ),
        ),
      );
  }

  /// Ersetzt den Inhalt durch einen Vorschlag; Kennung bleibt.
  Future<void> _propose() async {
    final p = await ProposalScreen.open(context, widget.app);
    if (p == null || !mounted) return;
    final before = _draft;
    _open = null;
    _update(
      _draft.copyWith(
        name: p.name,
        description: p.description,
        category: () => p.category,
        blocks: p.blocks,
      ),
    );
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: const Text('Vorschlag übernommen'),
          persist: false,
          duration: const Duration(seconds: 8),
          action: SnackBarAction(
            label: 'Rückgängig',
            onPressed: () {
              if (mounted) _update(before);
            },
          ),
        ),
      );
  }

  void _removeBlock(DraftBlock b) => _remove([
    for (final x in _draft.blocks)
      if (x.uid != b.uid) x,
  ], b.series ? 'Serie' : 'Schritt');

  void _removeStep(DraftBlock b, DraftStep s) {
    if (b.steps.length == 1) return _removeBlock(b);
    final rest = b.copyWith(
      steps: [
        for (final x in b.steps)
          if (x.uid != s.uid) x,
      ],
    );
    _remove([
      for (final x in _draft.blocks) x.uid == b.uid ? rest : x,
    ], 'Schritt');
  }

  void _duplicateBlock(DraftBlock b) {
    final copy = b.duplicate();
    final blocks = [..._draft.blocks];
    blocks.insert(blocks.indexWhere((x) => x.uid == b.uid) + 1, copy);
    _updateBlocks(blocks);
  }

  void _insertStep(DraftBlock b, int at, DraftStep s) {
    _open = s.uid;
    _replaceBlock(b.copyWith(steps: [...b.steps]..insert(at, s)));
  }

  void _moveStep(DraftBlock b, int from, int to) {
    final steps = [...b.steps];
    steps.insert(to, steps.removeAt(from));
    _replaceBlock(b.copyWith(steps: steps));
  }

  void _moveBlock(int from, int to) {
    final blocks = [..._draft.blocks];
    blocks.insert(to, blocks.removeAt(from));
    _updateBlocks(blocks);
  }

  Future<void> _save() async {
    if (_draft.name.trim().isEmpty) {
      setState(() => _nameMissing = true);
      return;
    }
    if (_draft.blocks.isEmpty || _saving) return;
    setState(() => _saving = true);
    try {
      await widget.app.customWorkouts.save(_draft);
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Workout konnte nicht gespeichert werden: $e')),
      );
      return;
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    Navigator.pop(context, widget.app.customWorkouts.byId(_draft.id));
  }

  Future<void> _confirmLeave() async {
    final leave = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Änderungen verwerfen?'),
        content: const Text('Dein Workout ist noch nicht gespeichert.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Weiter bearbeiten'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Verwerfen'),
          ),
        ],
      ),
    );
    if (leave == true && mounted) {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope<Workout>(
      canPop: !_dirty || _saving,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmLeave();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.title),
          actions: [
            FtpChip(app: widget.app),
            const SizedBox(width: KkSpace.m),
            FilledButton(
              onPressed: _draft.blocks.isEmpty || _saving ? null : _save,
              child: const Text('Speichern'),
            ),
            const SizedBox(width: KkSpace.l),
          ],
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1000),
            child: ValueListenableBuilder(
              valueListenable: widget.app.ftp,
              builder: (context, ftp, _) => Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(KkSpace.l),
                    child: _head(),
                  ),
                  const Divider(height: 1),
                  Expanded(child: _list(ftp)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _head() {
    final w = _preview;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: DraftTextField(
                key: const Key('builder-name'),
                label: 'Name',
                value: _draft.name,
                maxLength: 80,
                error: _nameMissing ? 'Gib deinem Workout einen Namen.' : null,
                onChanged: (s) => _update(_draft.copyWith(name: s)),
              ),
            ),
            const SizedBox(width: KkSpace.m),
            SizedBox(
              width: 260,
              child: InputDecorator(
                decoration: const InputDecoration(labelText: 'Kategorie'),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<WorkoutCategory?>(
                    key: const Key('builder-category'),
                    isDense: true,
                    isExpanded: true,
                    value: _draft.category,
                    items: [
                      DropdownMenuItem(
                        child: Text(
                          'Automatisch (${_draft.suggestedCategory.label})',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      // Eigene FTP-Tests würde niemand auswerten.
                      for (final c in WorkoutCategory.values)
                        if (c != WorkoutCategory.test)
                          DropdownMenuItem(value: c, child: Text(c.label)),
                    ],
                    onChanged: (c) =>
                        _update(_draft.copyWith(category: () => c)),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: KkSpace.m),
        SizedBox(
          height: 120,
          child: _Chart(
            draft: _draft,
            preview: w,
            selected: _open,
            onSelect: (uid) => setState(() => _open = uid),
          ),
        ),
        const SizedBox(height: KkSpace.s),
        Text(
          [
            formatClock(Duration(seconds: w.durationSec)),
            'TSS ${w.tss}',
            'IF ${w.intensityFactor!.toStringAsFixed(2)}',
            w.category.label,
          ].join(' · '),
          key: const Key('builder-facts'),
          style: KkType.body.copyWith(fontWeight: FontWeight.w600),
        ),
      ],
    );
  }

  Widget _list(int ftp) {
    final blocks = _draft.blocks;
    return ReorderableListView.builder(
      padding: const EdgeInsets.all(KkSpace.l),
      buildDefaultDragHandles: false,
      header: Padding(
        padding: const EdgeInsets.only(bottom: KkSpace.l),
        child: _AddBar(onAdd: _add, onPropose: _propose),
      ),
      footer: Padding(
        padding: const EdgeInsets.only(top: KkSpace.s),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (blocks.isEmpty)
              const Padding(
                padding: EdgeInsets.only(bottom: KkSpace.l),
                child: Text('Füge oben den ersten Schritt hinzu.'),
              ),
            DraftTextField(
              key: const Key('builder-description'),
              label: 'Beschreibung (optional)',
              value: _draft.description,
              minLines: 2,
              maxLines: 5,
              onChanged: (s) => _update(_draft.copyWith(description: s)),
            ),
          ],
        ),
      ),
      itemCount: blocks.length,
      onReorderItem: _moveBlock,
      itemBuilder: (context, i) => Padding(
        key: ValueKey(blocks[i].uid),
        padding: const EdgeInsets.only(bottom: KkSpace.s),
        child: _block(blocks[i], i, ftp),
      ),
    );
  }

  Widget _block(DraftBlock b, int index, int ftp) {
    final handle = ReorderableDragStartListener(
      index: index,
      child: const MouseRegion(
        cursor: SystemMouseCursors.grab,
        child: Padding(
          padding: EdgeInsets.all(KkSpace.s),
          child: Icon(Icons.drag_indicator, color: KkColors.inkFaint),
        ),
      ),
    );
    StepTile tile(DraftStep s, {Widget? leading, List<Widget>? actions}) =>
        StepTile(
          key: ValueKey(s.uid),
          step: s,
          ftp: ftp,
          open: _open == s.uid,
          leading: leading,
          actions: actions ?? const [],
          onToggle: () => setState(() => _open = _open == s.uid ? null : s.uid),
          onChanged: _replaceStep,
        );

    if (!b.series) {
      final s = b.steps.single;
      return Card(
        child: tile(
          s,
          leading: handle,
          actions: [
            _icon(Icons.copy, 'Duplizieren', () => _duplicateBlock(b)),
            _icon(Icons.delete_outline, 'Löschen', () => _removeBlock(b)),
          ],
        ),
      );
    }
    final n = b.steps.length;
    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: KkSpace.s),
            child: Row(
              children: [
                handle,
                Expanded(
                  child: Wrap(
                    spacing: KkSpace.m,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      StepperField<int>(
                        key: ValueKey('repeat-${b.uid}'),
                        label: 'Wiederholungen',
                        value: b.repeat,
                        min: DraftLimits.minRepeat,
                        max: DraftLimits.maxRepeat,
                        step: (v, d) => v! + d,
                        format: (v) => '$v',
                        parse: (s) => int.tryParse(s.trim()),
                        onChanged: (v) => _replaceBlock(b.copyWith(repeat: v)),
                      ),
                      Text(
                        'zusammen '
                        '${formatClock(Duration(seconds: b.durationSec))}',
                      ),
                    ],
                  ),
                ),
                _icon(
                  Icons.copy,
                  'Serie duplizieren',
                  () => _duplicateBlock(b),
                ),
                _icon(
                  Icons.delete_outline,
                  'Serie löschen',
                  () => _removeBlock(b),
                ),
                const SizedBox(width: KkSpace.s),
              ],
            ),
          ),
          for (final (i, s) in b.steps.indexed) ...[
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.only(left: KkSpace.xl),
              child: tile(
                s,
                actions: [
                  _icon(
                    Icons.arrow_upward,
                    'Nach oben',
                    i == 0 ? null : () => _moveStep(b, i, i - 1),
                  ),
                  _icon(
                    Icons.arrow_downward,
                    'Nach unten',
                    i == n - 1 ? null : () => _moveStep(b, i, i + 1),
                  ),
                  _icon(
                    Icons.copy,
                    'Duplizieren',
                    () => _insertStep(b, i + 1, s.duplicate()),
                  ),
                  _icon(
                    Icons.delete_outline,
                    'Löschen',
                    () => _removeStep(b, s),
                  ),
                ],
              ),
            ),
          ],
          const Divider(height: 1),
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.only(left: KkSpace.xl),
              child: TextButton.icon(
                icon: const Icon(Icons.add),
                label: const Text('Schritt in dieser Serie'),
                onPressed: () =>
                    _insertStep(b, n, DraftStep.of(SegmentKind.work)),
              ),
            ),
          ),
        ],
      ),
    );
  }

  static Widget _icon(IconData icon, String tip, VoidCallback? onPressed) =>
      IconButton(
        tooltip: tip,
        icon: Icon(icon, size: 20),
        onPressed: onPressed,
      );
}

/// Knöpfe zum Hinzufügen.
class _AddBar extends StatelessWidget {
  const _AddBar({required this.onAdd, required this.onPropose});
  final ValueChanged<DraftBlock> onAdd;
  final VoidCallback onPropose;

  @override
  Widget build(BuildContext context) {
    Widget button(String label, DraftBlock Function() make) =>
        OutlinedButton.icon(
          icon: const Icon(Icons.add, size: 18),
          label: Text(label),
          onPressed: () => onAdd(make()),
        );
    DraftBlock single(SegmentKind k) => DraftBlock.single(DraftStep.of(k));
    return Wrap(
      spacing: KkSpace.s,
      runSpacing: KkSpace.s,
      children: [
        FilledButton.icon(
          icon: const Icon(Icons.auto_awesome_outlined, size: 18),
          label: const Text('Vorschlag erstellen'),
          onPressed: onPropose,
        ),
        button('Intervallserie', DraftBlock.intervals),
        button('Intervall', () => single(SegmentKind.work)),
        button('Erholung', () => single(SegmentKind.recovery)),
        button('Freie Fahrt', () => single(SegmentKind.free)),
        button('Aufwärmen', () => single(SegmentKind.warmup)),
        button('Ausfahren', () => single(SegmentKind.cooldown)),
      ],
    );
  }
}

/// Profil des Workouts; ein Klick auf einen Block klappt seinen Schritt auf.
/// Der offene Schritt ist unten schwarz markiert, bei Serien jede Runde.
class _Chart extends StatelessWidget {
  const _Chart({
    required this.draft,
    required this.preview,
    required this.selected,
    required this.onSelect,
  });

  final WorkoutDraft draft;
  final Workout preview;
  final int? selected;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final steps = draft.ridden.toList();
    return LayoutBuilder(
      builder: (context, box) => GestureDetector(
        key: const Key('builder-chart'),
        behavior: HitTestBehavior.opaque,
        onTapUp: (d) {
          if (steps.isEmpty) return;
          final at = preview.segmentAt(
            d.localPosition.dx / box.maxWidth * preview.durationSec,
          );
          if (at != null) onSelect(steps[at.index].uid);
        },
        child: Column(
          children: [
            Expanded(child: WorkoutProfile(segments: hudSegmentsOf(preview))),
            const SizedBox(height: 3),
            SizedBox(
              height: 4,
              width: double.infinity,
              child: CustomPaint(painter: _SelectionPainter(steps, selected)),
            ),
          ],
        ),
      ),
    );
  }
}

class _SelectionPainter extends CustomPainter {
  _SelectionPainter(this.steps, this.selected);
  final List<DraftStep> steps;
  final int? selected;

  @override
  void paint(Canvas canvas, Size size) {
    final total = steps.fold(0, (s, x) => s + x.durationSec);
    if (total == 0) return;
    var t = 0;
    for (final s in steps) {
      final x0 = t / total * size.width;
      t += s.durationSec;
      if (s.uid != selected) continue;
      final x1 = t / total * size.width;
      canvas.drawRect(
        Rect.fromLTRB(x0, 0, x1 - x0 > 3 ? x1 - 1 : x1, size.height),
        Paint()..color = KkColors.ink,
      );
    }
  }

  @override
  bool shouldRepaint(_SelectionPainter old) =>
      old.steps != steps || old.selected != selected;
}
