import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../builder/workout_draft.dart';
import '../coach/generator.dart';
import '../workouts/workout.dart';
import '../workouts/workout_library.dart';
import 'builder/workout_builder_screen.dart';
import 'main_actions.dart';
import 'workout_detail_screen.dart';
import '../player/hud_mapping.dart';
import '../theme/tokens.dart';
import 'training/workout_profile.dart';

/// Workoutbibliothek: Workouts durchsuchen, filtern und sortieren. Wird von der
/// Startseite (Tagesvorschlag) aus geöffnet.
class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key, required this.app});
  final AppState app;

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

enum _Length {
  any('Alle', null, null),
  short('bis 45 min', null, 45),
  medium('45–75 min', 45, 75),
  long('über 75 min', 75, null);

  const _Length(this.label, this.min, this.max);
  final String label;
  final int? min;
  final int? max;
}

class _LibraryScreenState extends State<LibraryScreen> {
  WorkoutCategory? _category;
  String? _source;
  _Length _length = _Length.any;
  String _query = '';
  WorkoutSort _sort = WorkoutSort.library;
  bool _ascending = true;

  List<Workout> _visible(WorkoutLibrary lib) {
    final q = _query.trim().toLowerCase();
    return sortWorkouts(
      lib
          .filter(
            category: _category,
            source: _source,
            minMinutes: _length.min,
            maxMinutes: _length.max,
          )
          .where((w) => q.isEmpty || w.name.toLowerCase().contains(q)),
      _sort,
      ascending: _ascending,
    );
  }

  @override
  void initState() {
    super.initState();
    widget.app.customWorkouts.addListener(_customChanged);
  }

  @override
  void dispose() {
    widget.app.customWorkouts.removeListener(_customChanged);
    super.dispose();
  }

  void _customChanged() => setState(() {
    // Mit dem letzten Workout einer Quelle verschwindet auch ihr Filter.
    final custom = widget.app.customWorkouts;
    if ((_source == customWorkoutSource.name && custom.selfBuilt.isEmpty) ||
        (_source == generatorSource.name && custom.generated.isEmpty)) {
      _source = null;
    }
  });

  void _open(Workout w) => Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => WorkoutDetailScreen(app: widget.app, workout: w),
    ),
  );

  Future<void> _build() async {
    final w = await WorkoutBuilderScreen.create(context, widget.app);
    if (w != null && mounted) _open(w);
  }

  @override
  Widget build(BuildContext context) {
    final app = widget.app;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Workouts'),
        actions: [
          TextButton.icon(
            icon: const Icon(Icons.add),
            label: const Text('Workout bauen'),
            onPressed: _build,
          ),
          const SizedBox(width: 8),
          FtpChip(app: app),
          const SizedBox(width: 16),
        ],
      ),
      body: FutureBuilder(
        future: app.library,
        builder: (context, snap) {
          if (snap.hasError) {
            return Center(
              child: Text(
                'Workouts konnten nicht geladen werden: ${snap.error}',
              ),
            );
          }
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          // Selbst gebaute Workouts stehen vorne, dann die generierten.
          final lib = WorkoutLibrary([
            ...app.customWorkouts.selfBuilt,
            ...app.customWorkouts.generated,
            ...snap.data!.workouts,
          ]);
          final list = _visible(lib);
          final ratings = app.history.value.ratings;
          return Column(
            children: [
              _Filters(
                category: _category,
                source: _source,
                sources: lib.sources,
                length: _length,
                onCategory: (c) => setState(() => _category = c),
                onSource: (s) => setState(() => _source = s),
                onLength: (l) => setState(() => _length = l),
                onQuery: (q) => setState(() => _query = q),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    Text('${list.length} Workouts'),
                    const Spacer(),
                    _SortControl(
                      sort: _sort,
                      ascending: _ascending,
                      onSort: (s) => setState(() {
                        // Neue Sortierung startet aufsteigend.
                        if (s != _sort) _ascending = true;
                        _sort = s;
                      }),
                      onToggleDirection: () =>
                          setState(() => _ascending = !_ascending),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView.builder(
                  itemCount: list.length,
                  itemBuilder: (context, i) => _WorkoutTile(
                    workout: list[i],
                    liked: ratings[list[i].id],
                    onTap: () => _open(list[i]),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _Filters extends StatelessWidget {
  const _Filters({
    required this.category,
    required this.source,
    required this.sources,
    required this.length,
    required this.onCategory,
    required this.onSource,
    required this.onLength,
    required this.onQuery,
  });

  final WorkoutCategory? category;
  final String? source;
  final List<WorkoutSource> sources;
  final _Length length;
  final ValueChanged<WorkoutCategory?> onCategory;
  final ValueChanged<String?> onSource;
  final ValueChanged<_Length> onLength;
  final ValueChanged<String> onQuery;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: 'Workout suchen',
              border: OutlineInputBorder(),
              isDense: true,
            ),
            onChanged: onQuery,
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              ChoiceChip(
                label: const Text('Alle'),
                selected: category == null,
                onSelected: (_) => onCategory(null),
              ),
              for (final c in WorkoutCategory.values)
                ChoiceChip(
                  label: Text(c.label),
                  selected: category == c,
                  onSelected: (_) => onCategory(category == c ? null : c),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            children: [
              for (final l in _Length.values)
                ChoiceChip(
                  label: Text(l.label),
                  selected: length == l,
                  onSelected: (_) => onLength(l),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              ChoiceChip(
                label: const Text('Alle Quellen'),
                selected: source == null,
                onSelected: (_) => onSource(null),
              ),
              for (final s in sources)
                ChoiceChip(
                  label: Text(sourceLabel(s)),
                  tooltip: s.name,
                  selected: source == s.name,
                  onSelected: (_) => onSource(source == s.name ? null : s.name),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Auswahl der Sortierung plus Umschalter für die Richtung.
class _SortControl extends StatelessWidget {
  const _SortControl({
    required this.sort,
    required this.ascending,
    required this.onSort,
    required this.onToggleDirection,
  });

  final WorkoutSort sort;
  final bool ascending;
  final ValueChanged<WorkoutSort> onSort;
  final VoidCallback onToggleDirection;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text('Sortieren nach '),
        DropdownButton<WorkoutSort>(
          key: const Key('library-sort'),
          value: sort,
          underline: const SizedBox.shrink(),
          items: [
            for (final s in WorkoutSort.values)
              DropdownMenuItem(value: s, child: Text(s.label)),
          ],
          onChanged: (s) {
            if (s != null) onSort(s);
          },
        ),
        IconButton(
          key: const Key('library-sort-direction'),
          tooltip: ascending ? 'Aufsteigend' : 'Absteigend',
          icon: Icon(ascending ? Icons.arrow_upward : Icons.arrow_downward),
          onPressed: onToggleDirection,
        ),
      ],
    );
  }
}

class _WorkoutTile extends StatelessWidget {
  const _WorkoutTile({required this.workout, this.liked, required this.onTap});
  final Workout workout;

  /// Letzte Bewertung des Fahrers, null ohne.
  final bool? liked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final w = workout;
    final facts = [
      w.category.label,
      sourceLabel(w.source),
      formatClock(Duration(seconds: w.durationSec)),
      if (w.tss != null) 'TSS ${w.tss}',
      if (w.intensityFactor != null)
        'IF ${w.intensityFactor!.toStringAsFixed(2)}',
    ].join(' · ');
    return ListTile(
      onTap: onTap,
      title: Text(w.name),
      trailing: switch (liked) {
        true => const Tooltip(
          message: 'Gut bewertet',
          child: Icon(Icons.thumb_up_outlined, color: KkColors.success),
        ),
        false => const Tooltip(
          message: 'Schlecht bewertet, wird nicht mehr vorgeschlagen',
          child: Icon(Icons.thumb_down_outlined, color: KkColors.inkMuted),
        ),
        null => null,
      },
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(facts),
          const SizedBox(height: 4),
          SizedBox(
            height: 28,
            child: WorkoutProfile(
              segments: hudSegmentsOf(w),
              showFtpLine: false,
            ),
          ),
        ],
      ),
    );
  }
}
