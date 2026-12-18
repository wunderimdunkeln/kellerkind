import 'package:flutter_test/flutter_test.dart';
import 'package:kellerkind/workouts/workout.dart';
import 'package:kellerkind/workouts/workout_library.dart';

List<Workout> _file(String source, List<(String, String, int, int?, double?)> ws) =>
    parseWorkoutFile({
      'formatVersion': 1,
      'source': {'name': source},
      'workouts': [
        for (final (id, cat, min, tss, ifac) in ws)
          {
            'id': id,
            'name': id,
            'category': cat,
            'tss': ?tss,
            'intensityFactor': ?ifac,
            'segments': [
              {'durationSec': min * 60, 'powerStart': 0.6, 'kind': 'work'},
            ],
          },
      ],
    });

void main() {
  final lib = WorkoutLibrary([
    ..._file('Kellerkind', [
      ('Charlie', 'threshold', 60, 70, 0.85),
      ('alpha', 'endurance', 90, 60, 0.65),
    ]),
    ..._file('Domestique', [
      ('Bravo', 'vo2max', 45, 55, 0.90),
      ('Delta', 'recovery', 30, null, null),
    ]),
  ]);

  List<String> ids(List<Workout> ws) => [for (final w in ws) w.id];

  test('Quellen in Bibliotheksreihenfolge, Kellerkind heißt „Eigene“', () {
    expect([for (final s in lib.sources) s.name], ['Kellerkind', 'Domestique']);
    expect(sourceLabel(lib.sources.first), 'Eigene');
    expect(sourceLabel(lib.sources.last), 'Domestique');
  });

  test('Filter nach Quelle', () {
    expect(ids(lib.filter(source: 'Domestique')), ['Bravo', 'Delta']);
    expect(ids(lib.filter(source: 'Kellerkind', minMinutes: 70)), ['alpha']);
  });

  test('Standard behält die Bibliotheksreihenfolge', () {
    expect(ids(sortWorkouts(lib.workouts, WorkoutSort.library)),
        ['Charlie', 'alpha', 'Bravo', 'Delta']);
    expect(
        ids(sortWorkouts(lib.workouts, WorkoutSort.library, ascending: false)),
        ['Delta', 'Bravo', 'alpha', 'Charlie']);
  });

  test('Name ohne Groß-/Kleinschreibung', () {
    expect(ids(sortWorkouts(lib.workouts, WorkoutSort.name)),
        ['alpha', 'Bravo', 'Charlie', 'Delta']);
  });

  test('Länge auf- und absteigend', () {
    expect(ids(sortWorkouts(lib.workouts, WorkoutSort.duration)),
        ['Delta', 'Bravo', 'Charlie', 'alpha']);
    expect(
        ids(sortWorkouts(lib.workouts, WorkoutSort.duration, ascending: false)),
        ['alpha', 'Charlie', 'Bravo', 'Delta']);
  });

  test('TSS und IF, fehlende Werte immer am Ende', () {
    expect(ids(sortWorkouts(lib.workouts, WorkoutSort.tss)),
        ['Bravo', 'alpha', 'Charlie', 'Delta']);
    expect(ids(sortWorkouts(lib.workouts, WorkoutSort.tss, ascending: false)),
        ['Charlie', 'alpha', 'Bravo', 'Delta']);
    expect(
        ids(sortWorkouts(lib.workouts, WorkoutSort.intensity,
            ascending: false)),
        ['Bravo', 'Charlie', 'alpha', 'Delta']);
  });

  test('Quelle, innerhalb der Quelle nach Name', () {
    expect(ids(sortWorkouts(lib.workouts, WorkoutSort.source)),
        ['alpha', 'Charlie', 'Bravo', 'Delta']);
    expect(ids(sortWorkouts(lib.workouts, WorkoutSort.source, ascending: false)),
        ['Bravo', 'Delta', 'alpha', 'Charlie']);
  });

  test('Kategorie in Reihenfolge der Kategorien', () {
    expect(ids(sortWorkouts(lib.workouts, WorkoutSort.category)),
        ['Delta', 'alpha', 'Charlie', 'Bravo']);
  });
}
