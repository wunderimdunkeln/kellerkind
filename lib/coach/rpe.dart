/// RPE (Rate of Perceived Exertion): wie anstrengend sich eine Einheit
/// insgesamt angefühlt hat, auf der Skala 1–10 (Borg CR10, Session-RPE).
///
/// Der Trainingsberater vergleicht die Angabe mit dem, was für das Workout
/// zu erwarten war: Fühlt sich eine Einheit leichter an als erwartet, steigt
/// die Stufe schneller; mehrere Einheiten in Folge härter als erwartet machen
/// die Vorschläge der nächsten Tage zurückhaltender.
library;

import '../workouts/workout.dart';
import 'history.dart';

/// Eine Stufe der RPE-Skala mit deutscher Beschreibung.
class RpeStep {
  const RpeStep(this.value, this.label, this.hint);
  final int value;
  final String label;
  final String hint;
}

const rpeScale = <RpeStep>[
  RpeStep(1, 'Sehr leicht', 'Kaum Anstrengung, wie locker Ausrollen.'),
  RpeStep(2, 'Leicht', 'Entspannt, Unterhaltung mühelos möglich.'),
  RpeStep(3, 'Locker', 'Angenehm, ganze Sätze ohne Pause.'),
  RpeStep(4, 'Mäßig', 'Spürbar, aber gut zu halten.'),
  RpeStep(5, 'Etwas schwer', 'Sprechen geht noch, aber lieber kurz.'),
  RpeStep(6, 'Schwer', 'Konzentration nötig, nur kurze Sätze.'),
  RpeStep(7, 'Sehr schwer', 'Nur noch einzelne Worte, Beine brennen.'),
  RpeStep(8, 'Hart', 'Gerade noch durchgehalten.'),
  RpeStep(9, 'Sehr hart', 'Kurz vor dem Abbruch.'),
  RpeStep(10, 'Maximal', 'Nichts ging mehr, alles gegeben.'),
];

RpeStep rpeStep(int value) => rpeScale[(value.clamp(1, 10)) - 1];

/// Typische RPE einer Einheit mittlerer Stufe je Kategorie.
const _baseRpe = <WorkoutCategory, double>{
  WorkoutCategory.recovery: 2,
  WorkoutCategory.endurance: 4,
  WorkoutCategory.tempo: 5,
  WorkoutCategory.sweetspot: 6,
  WorkoutCategory.threshold: 7,
  WorkoutCategory.overunder: 7.5,
  WorkoutCategory.vo2max: 8,
  WorkoutCategory.anaerobic: 8.5,
  WorkoutCategory.sprint: 7,
  WorkoutCategory.test: 9,
};

/// Erwartete RPE für eine Einheit der Stufe [rideLevel], wenn die eigene
/// Stufe in der Kategorie [ownLevel] ist. Eine Einheit über der eigenen Stufe
/// darf sich härter anfühlen, eine darunter leichter.
double expectedRpe(
  WorkoutCategory category, {
  double? rideLevel,
  double? ownLevel,
}) {
  var e = _baseRpe[category] ?? 6;
  if (rideLevel != null && ownLevel != null) {
    e += (rideLevel - ownLevel) * 0.4;
  }
  return e.clamp(1.0, 10.0);
}

/// Übersetzt die Abweichung der RPE vom Erwarteten in ein Gefühl, mit dem
/// die Fortschrittsstufen rechnen.
RideFeeling feelingFromRpe(int rpe, double expected) {
  final dev = rpe - expected;
  if (rpe >= 10 || dev >= 2) return RideFeeling.allOut;
  if (dev >= 1) return RideFeeling.hard;
  if (dev <= -1.5) return RideFeeling.easy;
  return RideFeeling.moderate;
}

/// Ab dieser mittleren Abweichung der letzten Einheiten reagiert der Berater.
const rpeTrendThreshold = 1.5;
