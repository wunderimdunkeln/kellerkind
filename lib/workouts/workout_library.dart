import 'dart:convert';

import 'package:flutter/services.dart' show AssetBundle, rootBundle;

import 'workout.dart';

/// Alle mitgelieferten Workouts. Eigene Klassiker stehen vorne.
class WorkoutLibrary {
  WorkoutLibrary(this.workouts);

  static const assetFiles = [
    'assets/workouts/kellerkind.json',
    'assets/workouts/domestique.json',
    'assets/workouts/cyclingintervals.json',
    'assets/workouts/vekta.json',
  ];

  final List<Workout> workouts;

  static Future<WorkoutLibrary> load([AssetBundle? bundle]) async {
    final b = bundle ?? rootBundle;
    final all = <Workout>[];
    for (final f in assetFiles) {
      final raw = await b.loadString(f);
      all.addAll(parseWorkoutFile(jsonDecode(raw) as Map<String, dynamic>));
    }
    return WorkoutLibrary(List.unmodifiable(all));
  }

  Workout? byId(String id) {
    for (final w in workouts) {
      if (w.id == id) return w;
    }
    return null;
  }

  /// Alle Quellen in Bibliotheksreihenfolge (eigene Workouts zuerst).
  List<WorkoutSource> get sources {
    final seen = <String>{};
    return [
      for (final w in workouts)
        if (seen.add(w.source.name)) w.source,
    ];
  }

  /// Workouts einer Kategorie und Quelle (Name der Quelle), optional mit
  /// Dauer in Minuten zwischen [minMinutes] und [maxMinutes].
  List<Workout> filter({
    WorkoutCategory? category,
    String? source,
    int? minMinutes,
    int? maxMinutes,
  }) {
    return workouts.where((w) {
      if (category != null && w.category != category) return false;
      if (source != null && w.source.name != source) return false;
      final m = w.durationSec / 60;
      if (minMinutes != null && m < minMinutes) return false;
      if (maxMinutes != null && m > maxMinutes) return false;
      return true;
    }).toList();
  }
}

/// Wonach die Bibliothek sortiert werden kann.
enum WorkoutSort {
  library('Standard'),
  name('Name'),
  duration('Länge'),
  tss('TSS'),
  intensity('IF'),
  category('Kategorie'),
  source('Quelle');

  const WorkoutSort(this.label);

  /// Deutsche Bezeichnung für die Oberfläche.
  final String label;
}

/// Name der Quelle, wie ihn die Oberfläche zeigt. Die Workouts des
/// Projekts heißen dort „Eigene“.
String sourceLabel(WorkoutSource s) => switch (s.name) {
  'Kellerkind' => 'Eigene',
  'Kellerkind-Generator' => 'Generiert',
  final name => name,
};

/// Sortiert [workouts] stabil nach [by]. Bei Gleichstand entscheidet der
/// Name, danach die ursprüngliche Reihenfolge. Workouts ohne Wert (TSS, IF)
/// stehen immer am Ende, egal in welche Richtung sortiert wird.
List<Workout> sortWorkouts(
  Iterable<Workout> workouts,
  WorkoutSort by, {
  bool ascending = true,
}) {
  final indexed = workouts.toList().asMap().entries.toList();
  if (by == WorkoutSort.library) {
    return [
      for (final e in ascending ? indexed : indexed.reversed) e.value,
    ];
  }
  // Reihenfolge der Quellen wie in der Bibliothek (eigene zuerst).
  final sourceRank = <String, int>{};
  for (final e in indexed) {
    sourceRank.putIfAbsent(e.value.source.name, () => sourceRank.length);
  }

  int byName(Workout a, Workout b) =>
      a.name.toLowerCase().compareTo(b.name.toLowerCase());

  int nullable(num? a, num? b) {
    if (a == null && b == null) return 0;
    if (a == null) return 1;
    if (b == null) return -1;
    return ascending ? a.compareTo(b) : b.compareTo(a);
  }

  int primary(Workout a, Workout b) {
    final dir = ascending ? 1 : -1;
    switch (by) {
      case WorkoutSort.library:
        return 0;
      case WorkoutSort.name:
        return dir * byName(a, b);
      case WorkoutSort.duration:
        return dir * a.durationSec.compareTo(b.durationSec);
      case WorkoutSort.tss:
        return nullable(a.tss, b.tss);
      case WorkoutSort.intensity:
        return nullable(a.intensityFactor, b.intensityFactor);
      case WorkoutSort.category:
        return dir * a.category.index.compareTo(b.category.index);
      case WorkoutSort.source:
        return dir *
            sourceRank[a.source.name]!.compareTo(sourceRank[b.source.name]!);
    }
  }

  indexed.sort((x, y) {
    var c = primary(x.value, y.value);
    if (c != 0) return c;
    if (by != WorkoutSort.name) {
      c = byName(x.value, y.value);
      if (c != 0) return c;
    }
    return x.key.compareTo(y.key);
  });
  return [for (final e in indexed) e.value];
}
