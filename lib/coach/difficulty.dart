/// Schwierigkeitsstufen für Workouts (1,0 bis 10,0), getrennt nach Kategorie.
///
/// Grundlage ist die "Arbeitsbelastung": Zeit oberhalb einer kategorietypischen
/// Leistungsschwelle, gewichtet mit der Intensität und der Länge der
/// zusammenhängenden Blöcke. Ein 20-Minuten-Block wiegt mehr als zehn
/// 2-Minuten-Blöcke bei gleicher Leistung. Die Stufen werden an der
/// mitgelieferten Bibliothek geeicht: Stufe 1 entspricht dem 5. Perzentil,
/// Stufe 10 dem 95. Perzentil der Workouts dieser Kategorie.
library;

import 'dart:math' as math;

import '../workouts/workout.dart';

/// Leistung (Anteil FTP), ab der Zeit in einer Kategorie als Arbeit zählt.
/// Für Regeneration zählt die reine Dauer.
const Map<WorkoutCategory, double> zoneFloor = {
  WorkoutCategory.recovery: 0.0,
  WorkoutCategory.endurance: 0.56,
  WorkoutCategory.tempo: 0.76,
  WorkoutCategory.sweetspot: 0.84,
  WorkoutCategory.threshold: 0.95,
  WorkoutCategory.overunder: 0.88,
  WorkoutCategory.vo2max: 1.06,
  WorkoutCategory.anaerobic: 1.21,
  WorkoutCategory.sprint: 1.5,
  WorkoutCategory.test: 0.9,
};

/// Arbeitsbelastung eines Workouts in "gewichteten Minuten".
double workStress(Workout w) => workStressOf(w.category, w.segments, w.durationSec);

double workStressOf(WorkoutCategory category, List<WorkoutSegment> segments, int durationSec) {
  final floor = zoneFloor[category]!;
  if (floor == 0) return durationSec / 60;
  const step = 5;
  var total = 0.0;
  var blockSec = 0.0;
  var blockSum = 0.0;
  void flush() {
    if (blockSec > 0) {
      final m = blockSec / 60;
      final rel = blockSum / blockSec / floor;
      total += m * rel * rel * (1 + 0.25 * math.log(1 + m));
    }
    blockSec = 0;
    blockSum = 0;
  }

  for (final s in segments) {
    if (s.isFree) {
      flush();
      continue;
    }
    for (var i = 0; i < s.durationSec; i += step) {
      final dt = math.min(step, s.durationSec - i);
      final p = s.powerAt(i.toDouble())!;
      if (p >= floor) {
        blockSec += dt;
        blockSum += p * dt;
      } else {
        flush();
      }
    }
  }
  flush();
  return total;
}

/// Bildet Arbeitsbelastung auf Stufen 1–10 ab, linear zwischen zwei
/// Eichpunkten je Kategorie.
class DifficultyScale {
  DifficultyScale(this._range);

  /// Eichpunkte aus der Bibliothek vom 18.12.2026 (p5, p95).
  factory DifficultyScale.defaults() => DifficultyScale({
        WorkoutCategory.recovery: (15.0, 100.0),
        WorkoutCategory.endurance: (16.0, 700.0),
        WorkoutCategory.tempo: (6.0, 128.0),
        WorkoutCategory.sweetspot: (5.6, 113.0),
        WorkoutCategory.threshold: (5.0, 100.0),
        WorkoutCategory.overunder: (12.8, 108.0),
        WorkoutCategory.vo2max: (1.9, 37.0),
        WorkoutCategory.anaerobic: (1.2, 18.0),
        WorkoutCategory.sprint: (1.2, 9.4),
        WorkoutCategory.test: (10.0, 60.0),
      });

  /// Eicht an einer Workout-Liste. Kategorien mit weniger als 20 Workouts
  /// behalten die Standardwerte.
  factory DifficultyScale.fromWorkouts(Iterable<Workout> workouts) {
    final byCat = <WorkoutCategory, List<double>>{};
    for (final w in workouts) {
      byCat.putIfAbsent(w.category, () => []).add(workStress(w));
    }
    final range = Map.of(DifficultyScale.defaults()._range);
    byCat.forEach((cat, v) {
      if (v.length < 20) return;
      v.sort();
      double q(double f) => v[math.min(v.length - 1, (f * v.length).floor())];
      final lo = math.max(0.5, q(0.05));
      final hi = math.max(lo * 1.5, q(0.95));
      range[cat] = (lo, hi);
    });
    return DifficultyScale(range);
  }

  final Map<WorkoutCategory, (double, double)> _range;

  double levelForStress(WorkoutCategory c, double stress) {
    final (lo, hi) = _range[c]!;
    final f = (stress - lo) / (hi - lo);
    return (1 + 9 * f).clamp(1.0, 10.0);
  }

  double level(Workout w) => levelForStress(w.category, workStress(w));
}
