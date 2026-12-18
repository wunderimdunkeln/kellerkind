/// Trainingsziele und Tagesform-Eingaben.
library;

import '../workouts/workout.dart';

/// Wofür trainiert wird. Die Gewichte geben an, wie oft eine Kategorie über
/// zwei Wochen dran sein soll (relativ zueinander).
enum TrainingGoal {
  baseFitness(
    'Grundlagenausdauer',
    'Viel lockere Ausdauer, dazu etwas Tempo und Sweet Spot.',
    {
      WorkoutCategory.endurance: 5,
      WorkoutCategory.tempo: 2,
      WorkoutCategory.sweetspot: 2,
      WorkoutCategory.recovery: 1,
    },
  ),
  ftp(
    'FTP steigern',
    'Sweet Spot und Schwelle als Kern, Ausdauer als Basis, ab und zu VO2max.',
    {
      WorkoutCategory.sweetspot: 3,
      WorkoutCategory.threshold: 3,
      WorkoutCategory.overunder: 2,
      WorkoutCategory.vo2max: 1,
      WorkoutCategory.endurance: 3,
      WorkoutCategory.recovery: 1,
    },
  ),
  climbing(
    'Kurze Anstiege und VO2max',
    'VO2max-Intervalle und Schwelle für steile, kurze Rampen.',
    {
      WorkoutCategory.vo2max: 3,
      WorkoutCategory.threshold: 2,
      WorkoutCategory.overunder: 1,
      WorkoutCategory.anaerobic: 1,
      WorkoutCategory.endurance: 3,
      WorkoutCategory.recovery: 1,
    },
  ),
  sprint(
    'Sprint und Antritt',
    'Sprints und anaerobe Intervalle, mit Grundlage und VO2max als Fundament.',
    {
      WorkoutCategory.sprint: 3,
      WorkoutCategory.anaerobic: 2,
      WorkoutCategory.vo2max: 1,
      WorkoutCategory.endurance: 3,
      WorkoutCategory.recovery: 1,
    },
  ),
  granFondo(
    'Lange Ausfahrten',
    'Lange Grundlage, Tempo und Sweet Spot für ausdauernde Leistung.',
    {
      WorkoutCategory.endurance: 4,
      WorkoutCategory.tempo: 3,
      WorkoutCategory.sweetspot: 2,
      WorkoutCategory.threshold: 1,
      WorkoutCategory.recovery: 1,
    },
  ),
  polarized(
    'Polarisiert',
    'Etwa 80 % locker, 20 % richtig hart, kaum Mittelbereich.',
    {
      WorkoutCategory.endurance: 6,
      WorkoutCategory.vo2max: 2,
      WorkoutCategory.threshold: 1,
      WorkoutCategory.recovery: 1,
    },
  );

  const TrainingGoal(this.label, this.description, this.weights);
  final String label;
  final String description;
  final Map<WorkoutCategory, int> weights;
}

/// Wie erholt sich der Fahrer heute fühlt.
enum RecoveryState {
  exhausted('Erschöpft', -2),
  tired('Müde', -1),
  normal('Normal', 0),
  fresh('Frisch', 1);

  const RecoveryState(this.label, this.score);
  final String label;
  final int score;
}

/// Wie die letzte Nacht war.
enum SleepQuality {
  veryPoor('Kaum geschlafen', 'unter 5 Stunden oder ständig wach', -2),
  poor('Schlecht', '5 bis 6 Stunden oder unruhig', -1),
  okay('Okay', '6 bis 7 Stunden', 0),
  good('Gut', 'über 7 Stunden, erholsam', 0);

  const SleepQuality(this.label, this.hint, this.score);
  final String label;
  final String hint;
  final int score;
}

/// Was der Fahrer für heute angibt.
class SessionRequest {
  const SessionRequest({
    required this.availableMinutes,
    required this.recovery,
    required this.goal,
    required this.date,
    this.sleep = SleepQuality.okay,
    this.category,
  });

  final int availableMinutes;
  final RecoveryState recovery;
  final TrainingGoal goal;
  final DateTime date;
  final SleepQuality sleep;

  /// Optional: der Fahrer will ausdrücklich diese Kategorie fahren.
  final WorkoutCategory? category;
}
