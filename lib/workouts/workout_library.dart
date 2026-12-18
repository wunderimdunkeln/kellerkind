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

  /// Workouts einer Kategorie, optional mit Dauer in Minuten zwischen
  /// [minMinutes] und [maxMinutes].
  List<Workout> filter({WorkoutCategory? category, int? minMinutes, int? maxMinutes}) {
    return workouts.where((w) {
      if (category != null && w.category != category) return false;
      final m = w.durationSec / 60;
      if (minMinutes != null && m < minMinutes) return false;
      if (maxMinutes != null && m > maxMinutes) return false;
      return true;
    }).toList();
  }
}
