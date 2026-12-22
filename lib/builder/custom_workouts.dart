import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../coach/generator.dart';
import '../workouts/workout.dart';
import 'workout_draft.dart';

/// The rider's self-built workouts and the generated ones they completed,
/// newest first, kept as
/// `custom_workouts.json` in the app-support folder.
class CustomWorkouts extends ChangeNotifier {
  CustomWorkouts({this.file, DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  static const formatVersion = 1;

  /// Null keeps everything in memory (tests).
  final File? file;
  final DateTime Function() _clock;

  List<WorkoutDraft> _drafts = const [];
  List<Workout> _workouts = const [];
  Future<void> _queue = Future.value();

  /// Entries this version could not read; written back unchanged.
  List<Object?> _unread = const [];

  /// Set when an existing file could not be read or moved aside. Saving
  /// would overwrite it, so it is refused.
  bool _locked = false;

  List<Workout> get workouts => _workouts;

  /// Built by the rider in the workout builder.
  Iterable<Workout> get selfBuilt => _workouts.where((w) => !isGenerated(w));

  /// Made by the generator and completed at least once.
  Iterable<Workout> get generated => _workouts.where(isGenerated);

  Workout? byId(String id) {
    for (final w in _workouts) {
      if (w.id == id) return w;
    }
    return null;
  }

  WorkoutDraft? draftOf(String id) {
    for (final d in _drafts) {
      if (d.id == id) return d;
    }
    return null;
  }

  /// Unused id for a new workout.
  String newId() {
    var n = _clock().microsecondsSinceEpoch;
    while (draftOf('custom-$n') != null) {
      n++;
    }
    return 'custom-$n';
  }

  /// Reads the file. An unreadable file is moved aside, not overwritten.
  Future<void> load() async {
    final f = file;
    if (f == null) return;
    try {
      if (!await f.exists()) return;
      final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      if (j['formatVersion'] != formatVersion) {
        throw FormatException('Unbekannte Version: ${j['formatVersion']}');
      }
      final drafts = <WorkoutDraft>[];
      final unread = <Object?>[];
      for (final e in j['workouts'] as List) {
        try {
          drafts.add(WorkoutDraft.fromJson(e as Map<String, dynamic>));
        } on Object catch (err) {
          debugPrint('Workout unlesbar: $err');
          unread.add(e);
        }
      }
      _unread = unread;
      _set(drafts);
    } on Object catch (e) {
      debugPrint('Eigene Workouts unlesbar: $e');
      try {
        final stamp = _clock().millisecondsSinceEpoch;
        await f.rename('${f.path}.$stamp.broken');
      } on Object {
        _locked = true;
      }
    }
  }

  /// Adds [draft] or replaces the one with the same id. Throws if it cannot
  /// be written; the list is unchanged then.
  Future<void> save(WorkoutDraft draft) => _change((all) {
    final i = all.indexWhere((d) => d.id == draft.id);
    return i < 0 ? [draft, ...all] : ([...all]..[i] = draft);
  });

  /// Puts a completed generated workout into the library. One that is already
  /// there stays as it is: the rider may have edited it.
  Future<void> keepGenerated(Workout w) => _change(
    (all) => all.any((d) => d.id == w.id)
        ? all
        : [WorkoutDraft.ofGenerated(w), ...all],
  );

  Future<void> delete(String id) => _change(
    (all) => [
      for (final d in all)
        if (d.id != id) d,
    ],
  );

  /// Changes run one after another; memory follows only after the file.
  Future<void> _change(List<WorkoutDraft> Function(List<WorkoutDraft>) edit) {
    final job = _queue.then((_) async {
      final next = edit(_drafts);
      await _write(next);
      _set(next);
    });
    _queue = job.catchError((Object _) {});
    return job;
  }

  Future<void> _write(List<WorkoutDraft> drafts) async {
    final f = file;
    if (f == null) return;
    if (_locked) {
      throw FileSystemException('Vorhandene Datei ist nicht lesbar', f.path);
    }
    await f.parent.create(recursive: true);
    // Temporary file first, so a crash mid-write keeps the old version.
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(
      jsonEncode({
        'formatVersion': formatVersion,
        'workouts': [for (final d in drafts) d.toJson(), ..._unread],
      }),
      flush: true,
    );
    await tmp.rename(f.path);
  }

  void _set(List<WorkoutDraft> drafts) {
    _drafts = List.unmodifiable(drafts);
    _workouts = List.unmodifiable([for (final d in drafts) d.build()]);
    notifyListeners();
  }
}
