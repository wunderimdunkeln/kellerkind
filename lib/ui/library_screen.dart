import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../ble/device_manager.dart';
import '../workouts/workout.dart';
import '../workouts/workout_library.dart';
import 'account_screen.dart';
import 'coach/coach_screen.dart';
import 'devices_screen.dart';
import 'history_screen.dart';
import 'settings_screen.dart';
import 'workout_detail_screen.dart';
import '../player/hud_mapping.dart';
import '../theme/tokens.dart';
import 'training/workout_profile.dart';

/// Start screen: browse and filter the workout library.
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
  _Length _length = _Length.any;
  String _query = '';

  List<Workout> _visible(WorkoutLibrary lib) {
    final q = _query.trim().toLowerCase();
    return lib
        .filter(
          category: _category,
          minMinutes: _length.min,
          maxMinutes: _length.max,
        )
        .where((w) => q.isEmpty || w.name.toLowerCase().contains(q))
        .toList();
  }

  Future<void> _editFtp() async {
    final controller = TextEditingController(
      text: widget.app.ftp.value.toString(),
    );
    final result = await showDialog<int>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Deine FTP'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(suffixText: 'W'),
          onSubmitted: (v) => Navigator.pop(context, int.tryParse(v)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(context, int.tryParse(controller.text)),
            child: const Text('Speichern'),
          ),
        ],
      ),
    );
    if (result != null && result >= 50 && result <= 600) {
      widget.app.ftp.value = result;
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = widget.app;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Kellerkind · Workouts'),
        actions: [
          ValueListenableBuilder(
            valueListenable: app.ftp,
            builder: (context, ftp, _) => ActionChip(
              avatar: const Icon(Icons.bolt, size: 18),
              label: Text('FTP $ftp W'),
              onPressed: _editFtp,
            ),
          ),
          const SizedBox(width: 8),
          TextButton.icon(
            icon: const Icon(Icons.auto_awesome),
            label: const Text('Tagesvorschlag'),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => CoachScreen(app: app, history: app.history),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Trainingsverlauf',
            icon: const Icon(Icons.history),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(builder: (_) => HistoryScreen(app: app)),
            ),
          ),
          ListenableBuilder(
            listenable: app.devices,
            builder: (context, _) => IconButton(
              tooltip: 'Geräte',
              icon: Icon(
                Icons.bluetooth,
                color: app.devices.trainerState == LinkState.connected
                    ? KkColors.success
                    : null,
              ),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => DevicesScreen(manager: app.devices),
                ),
              ),
            ),
          ),
          ListenableBuilder(
            listenable: app.account,
            builder: (context, _) => IconButton(
              tooltip: app.account.signedIn
                  ? 'Konto: ${app.account.email ?? ''}'
                  : 'Mit mybrevet-Konto anmelden',
              icon: Icon(
                app.account.signedIn ? Icons.person : Icons.person_outline,
                color: app.account.signedIn ? KkColors.success : null,
              ),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => AccountScreen(app: app),
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Einstellungen',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(builder: (_) => SettingsScreen(app: app)),
            ),
          ),
          const SizedBox(width: 8),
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
          final list = _visible(snap.data!);
          return Column(
            children: [
              _Filters(
                category: _category,
                length: _length,
                onCategory: (c) => setState(() => _category = c),
                onLength: (l) => setState(() => _length = l),
                onQuery: (q) => setState(() => _query = q),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text('${list.length} Workouts'),
                ),
              ),
              Expanded(
                child: ListView.builder(
                  itemCount: list.length,
                  itemBuilder: (context, i) => _WorkoutTile(
                    workout: list[i],
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            WorkoutDetailScreen(app: app, workout: list[i]),
                      ),
                    ),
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
    required this.length,
    required this.onCategory,
    required this.onLength,
    required this.onQuery,
  });

  final WorkoutCategory? category;
  final _Length length;
  final ValueChanged<WorkoutCategory?> onCategory;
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
        ],
      ),
    );
  }
}

class _WorkoutTile extends StatelessWidget {
  const _WorkoutTile({required this.workout, required this.onTap});
  final Workout workout;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final w = workout;
    final facts = [
      w.category.label,
      formatClock(Duration(seconds: w.durationSec)),
      if (w.tss != null) 'TSS ${w.tss}',
      if (w.intensityFactor != null)
        'IF ${w.intensityFactor!.toStringAsFixed(2)}',
    ].join(' · ');
    return ListTile(
      onTap: onTap,
      title: Text(w.name),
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
