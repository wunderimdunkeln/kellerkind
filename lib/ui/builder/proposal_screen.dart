import 'package:material_ui/material_ui.dart';

import '../../app_state.dart';
import '../../builder/workout_draft.dart';
import '../../builder/workout_proposals.dart';
import '../../player/hud_mapping.dart';
import '../../theme/tokens.dart';
import '../../workouts/workout.dart';
import '../training/workout_profile.dart';
import 'draft_fields.dart';

/// Vorschläge für den Builder: Angaben machen, Vorschlag auswählen. Schließt
/// sich mit dem gewählten [WorkoutDraft].
class ProposalScreen extends StatefulWidget {
  const ProposalScreen({
    super.key,
    required this.app,
    this.clock = DateTime.now,
  });

  final AppState app;
  final DateTime Function() clock;

  static Future<WorkoutDraft?> open(BuildContext context, AppState app) =>
      Navigator.push(
        context,
        MaterialPageRoute<WorkoutDraft>(
          builder: (_) => ProposalScreen(app: app),
        ),
      );

  @override
  State<ProposalScreen> createState() => _ProposalScreenState();
}

class _ProposalScreenState extends State<ProposalScreen> {
  ProposalEngine? _engine;
  String? _error;
  late final _levels = widget.app.history.value.levels(widget.clock());

  WorkoutCategory _category = WorkoutCategory.sweetspot;
  int _minutes = 60;
  ProposalHardness _hardness = ProposalHardness.fitting;
  ProposalStyle _style = ProposalStyle.any;

  final _seen = <String>{};
  List<WorkoutProposal> _proposals = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final lib = await widget.app.library;
      if (!mounted) return;
      _engine = ProposalEngine(lib.workouts);
      setState(_fresh);
    } on Object catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  ProposalRequest get _request => ProposalRequest(
    category: _category,
    minutes: _minutes,
    hardness: _hardness,
    style: _style,
    ownLevel: _levels.of(_category),
  );

  /// Die Zeit reicht nicht für die gewünschte Härte.
  bool get _tooEasy =>
      !_request.isSteady &&
      _proposals.isNotEmpty &&
      _proposals.every((p) => p.level < _request.targetLevel - 1);

  /// Neue Angaben: von vorn, die passendsten zuerst.
  void _fresh() {
    _seen.clear();
    _next();
  }

  void _next() {
    final engine = _engine;
    if (engine == null) return;
    var list = engine.propose(_request, exclude: _seen);
    if (list.isEmpty && _seen.isNotEmpty) {
      // Alle gezeigt, wieder von vorn.
      _seen.clear();
      list = engine.propose(_request);
    }
    _seen.addAll(list.map((p) => p.key));
    _proposals = list;
  }

  void _change(VoidCallback f) => setState(() {
    f();
    _fresh();
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Vorschlag erstellen')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1000),
          child: ListView(
            padding: const EdgeInsets.all(KkSpace.l),
            children: [
              _inputs(),
              const SizedBox(height: KkSpace.xl),
              if (_error != null)
                Text('Vorschläge nicht möglich: $_error')
              else if (_engine == null)
                const Center(child: CircularProgressIndicator())
              else ...[
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Vorschläge',
                        style: KkType.title.copyWith(fontSize: 16),
                      ),
                    ),
                    TextButton.icon(
                      icon: const Icon(Icons.refresh),
                      label: const Text('Andere Vorschläge'),
                      onPressed: () => setState(_next),
                    ),
                  ],
                ),
                const SizedBox(height: KkSpace.s),
                if (_proposals.isEmpty)
                  const Text(
                    'Dafür passt nichts in die Zeit. Probier eine längere '
                    'Dauer oder eine andere Härte.',
                  ),
                if (_tooEasy)
                  const Padding(
                    padding: EdgeInsets.only(bottom: KkSpace.m),
                    child: Text(
                      'Mehr ist in dieser Zeit nicht drin. Für die gewünschte '
                      'Härte brauchst du mehr Minuten.',
                    ),
                  ),
                for (final p in _proposals)
                  Padding(
                    padding: const EdgeInsets.only(bottom: KkSpace.m),
                    child: _ProposalCard(
                      proposal: p,
                      onUse: () => Navigator.pop(context, p.draft),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _inputs() {
    Widget group(String label, List<Widget> children) => Padding(
      padding: const EdgeInsets.only(bottom: KkSpace.l),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: KkSpace.s),
          Wrap(
            spacing: KkSpace.s,
            runSpacing: KkSpace.s,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: children,
          ),
        ],
      ),
    );
    final level = _levels.of(_category).toStringAsFixed(1).replaceAll('.', ',');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        group('Was willst du trainieren?', [
          for (final c in WorkoutCategory.values)
            if (c != WorkoutCategory.test)
              ChoiceChip(
                label: Text(c.label),
                selected: _category == c,
                onSelected: (_) => _change(() => _category = c),
              ),
        ]),
        group('Wie lange?', [
          for (final m in const [30, 45, 60, 75, 90, 120])
            ChoiceChip(
              label: Text('$m min'),
              selected: _minutes == m,
              onSelected: (_) => _change(() => _minutes = m),
            ),
          StepperField<int>(
            label: 'Minuten',
            value: _minutes,
            min: ProposalRequest.minMinutes,
            max: ProposalRequest.maxMinutes,
            step: (v, d) => v! + 5 * d,
            format: (v) => '$v',
            parse: (s) => int.tryParse(s.trim()),
            onChanged: (v) => _change(() => _minutes = v),
          ),
        ]),
        group('Wie hart?', [
          for (final h in ProposalHardness.values)
            ChoiceChip(
              label: Text(h.label),
              selected: _hardness == h,
              onSelected: (_) => _change(() => _hardness = h),
            ),
          Text(
            _request.isSteady
                ? 'bestimmt hier die Leistung, die Dauer bleibt gleich'
                : _levels.hasData(_category)
                ? 'gemessen an deiner Stufe $level in ${_category.label}'
                : 'noch kein Verlauf in ${_category.label}, Annahme: '
                      'Stufe $level',
            style: KkType.body.copyWith(color: KkColors.inkMuted),
          ),
        ]),
        group('Welcher Aufbau?', [
          for (final s in ProposalStyle.values)
            ChoiceChip(
              label: Text(s.label),
              selected: _style == s,
              onSelected: (_) => _change(() => _style = s),
            ),
        ]),
      ],
    );
  }
}

class _ProposalCard extends StatelessWidget {
  const _ProposalCard({required this.proposal, required this.onUse});
  final WorkoutProposal proposal;
  final VoidCallback onUse;

  @override
  Widget build(BuildContext context) {
    final w = proposal.workout;
    final level = proposal.level.toStringAsFixed(1).replaceAll('.', ',');
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(KkSpace.l),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(w.name, style: KkType.title.copyWith(fontSize: 16)),
                      const SizedBox(height: KkSpace.xs),
                      Text(
                        [
                          formatClock(Duration(seconds: w.durationSec)),
                          'Stufe $level',
                          'TSS ${w.tss}',
                          'IF ${w.intensityFactor!.toStringAsFixed(2)}',
                          proposal.basedOn == null
                              ? 'Trainingslehre'
                              : 'Nach Vorlage',
                        ].join(' · '),
                        style: KkType.body.copyWith(color: KkColors.inkMuted),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: KkSpace.m),
                FilledButton(onPressed: onUse, child: const Text('Übernehmen')),
              ],
            ),
            const SizedBox(height: KkSpace.m),
            SizedBox(
              height: 72,
              child: WorkoutProfile(segments: hudSegmentsOf(w)),
            ),
            const SizedBox(height: KkSpace.m),
            Text(proposal.why, style: KkType.body),
          ],
        ),
      ),
    );
  }
}
