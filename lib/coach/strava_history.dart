/// Strava-Aktivitäten als Trainingsverlauf für den Berater.
///
/// Strava liefert pro Aktivität nur eine Zusammenfassung (Dauer, Leistung,
/// Puls), keine Intervallstruktur. Daraus schätzen wir TSS und eine grobe
/// Kategorie. Fortschrittsstufen ändern sich durch Strava-Fahrten nicht,
/// sie fließen aber in Fitness, Ermüdung, Form und die Abwechslung ein.
library;

import 'dart:math' as math;

import '../workouts/workout.dart';
import 'history.dart';

/// Präfix der workoutId, an dem Strava-Einträge zu erkennen sind.
const stravaIdPrefix = 'strava:';

/// Zusammenfassung einer Strava-Aktivität, nur die Felder, die wir brauchen.
class StravaActivity {
  const StravaActivity({
    required this.id,
    required this.name,
    required this.sportType,
    required this.start,
    required this.movingSec,
    this.trainer = false,
    this.weightedWatts,
    this.averageWatts,
    this.deviceWatts = false,
    this.averageHr,
    this.maxHr,
    this.sufferScore,
    this.distanceM,
    this.elevationGainM,
    this.averageSpeedMs,
  });

  final int id;
  final String name;
  final String sportType;
  final DateTime start;
  final int movingSec;
  final bool trainer;

  /// Normalisierte Leistung laut Strava (nur mit Leistungsmesser).
  final double? weightedWatts;
  final double? averageWatts;

  /// true, wenn die Leistung gemessen und nicht von Strava geschätzt ist.
  final bool deviceWatts;
  final double? averageHr;
  final double? maxHr;

  /// "Relative Effort" von Strava, falls vorhanden.
  final double? sufferScore;

  /// Strecke, Höhenmeter und Durchschnittsgeschwindigkeit (bewegt), für
  /// das Fahrprofil (`speed_from_strava.dart`). Fehlen in Einträgen, die
  /// vor Version 1.0.25 gespeichert wurden.
  final double? distanceM;
  final double? elevationGainM;
  final double? averageSpeedMs;

  bool get isRide => _rideTypes.contains(sportType);

  static const _rideTypes = {
    'Ride',
    'VirtualRide',
    'GravelRide',
    'MountainBikeRide',
    'EBikeRide',
    'EMountainBikeRide',
    'Velomobile',
    'Handcycle',
  };

  /// Aus der JSON-Antwort von `GET /athlete/activities`.
  factory StravaActivity.fromApi(Map<String, dynamic> j) => StravaActivity(
    id: (j['id'] as num).toInt(),
    name: j['name'] as String? ?? '',
    sportType: (j['sport_type'] ?? j['type'] ?? 'Workout') as String,
    start: DateTime.parse(j['start_date'] as String),
    movingSec: ((j['moving_time'] ?? j['elapsed_time'] ?? 0) as num).toInt(),
    trainer: j['trainer'] == true,
    weightedWatts: (j['weighted_average_watts'] as num?)?.toDouble(),
    averageWatts: (j['average_watts'] as num?)?.toDouble(),
    deviceWatts: j['device_watts'] == true,
    averageHr: (j['average_heartrate'] as num?)?.toDouble(),
    maxHr: (j['max_heartrate'] as num?)?.toDouble(),
    sufferScore: (j['suffer_score'] as num?)?.toDouble(),
    distanceM: (j['distance'] as num?)?.toDouble(),
    elevationGainM: (j['total_elevation_gain'] as num?)?.toDouble(),
    averageSpeedMs: (j['average_speed'] as num?)?.toDouble(),
  );

  /// Für den lokalen Speicher (gleiche Feldnamen wie die API).
  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'sport_type': sportType,
    'start_date': start.toUtc().toIso8601String(),
    'moving_time': movingSec,
    'trainer': trainer,
    if (weightedWatts != null) 'weighted_average_watts': weightedWatts,
    if (averageWatts != null) 'average_watts': averageWatts,
    'device_watts': deviceWatts,
    if (averageHr != null) 'average_heartrate': averageHr,
    if (maxHr != null) 'max_heartrate': maxHr,
    if (sufferScore != null) 'suffer_score': sufferScore,
    if (distanceM != null) 'distance': distanceM,
    if (elevationGainM != null) 'total_elevation_gain': elevationGainM,
    if (averageSpeedMs != null) 'average_speed': averageSpeedMs,
  };
}

/// Wie die Intensität einer Aktivität bestimmt wurde.
enum IntensitySource { power, heartRate, estimate }

/// Geschätzte Belastung einer Strava-Aktivität.
class ActivityLoad {
  const ActivityLoad(this.intensity, this.tss, this.source);

  /// Intensity Factor (Anteil der FTP).
  final double intensity;
  final double tss;
  final IntensitySource source;
}

/// Schätzt IF und TSS.
///
/// 1. Mit gemessener Leistung: IF = normalisierte Leistung / FTP.
/// 2. Sonst mit Puls: IF ≈ Durchschnittspuls / Schwellenpuls, wobei der
///    Schwellenpuls auf 89 % des höchsten je gemessenen Pulses geschätzt wird.
/// 3. Sonst pauschal nach Sportart (Rad 0,65, Lauf 0,75, Rest 0,55).
ActivityLoad estimateActivityLoad(
  StravaActivity a, {
  required int ftp,
  double? athleteMaxHr,
}) {
  double intensity;
  IntensitySource source;
  final np = a.weightedWatts ?? a.averageWatts;
  if (a.isRide && a.deviceWatts && np != null && np > 0 && ftp > 0) {
    intensity = np / ftp;
    source = IntensitySource.power;
  } else if (a.averageHr != null &&
      athleteMaxHr != null &&
      athleteMaxHr > 120) {
    intensity = a.averageHr! / (athleteMaxHr * 0.89);
    source = IntensitySource.heartRate;
  } else {
    intensity = a.isRide
        ? 0.65
        : a.sportType.contains('Run')
        ? 0.75
        : 0.55;
    source = IntensitySource.estimate;
  }
  intensity = intensity.clamp(0.3, 1.3);
  final tss = a.movingSec / 3600 * intensity * intensity * 100;
  return ActivityLoad(intensity, tss, source);
}

/// Grobe Kategorie aus dem Intensity Factor einer ganzen Fahrt.
WorkoutCategory categoryForIntensity(double intensity) {
  if (intensity < 0.60) return WorkoutCategory.recovery;
  if (intensity < 0.76) return WorkoutCategory.endurance;
  if (intensity < 0.85) return WorkoutCategory.tempo;
  if (intensity < 0.92) return WorkoutCategory.sweetspot;
  return WorkoutCategory.threshold;
}

/// Wandelt Strava-Aktivitäten in Einträge für den Trainingsverlauf.
/// Aktivitäten unter 10 Minuten werden ignoriert.
List<CompletedRide> stravaRides(
  Iterable<StravaActivity> activities, {
  required int ftp,
}) {
  final list = activities.where((a) => a.movingSec >= 600).toList();
  final maxHr = list
      .map((a) => a.maxHr)
      .whereType<double>()
      .fold<double?>(null, (m, v) => m == null ? v : math.max(m, v));
  return [
    for (final a in list)
      () {
        final load = estimateActivityLoad(a, ftp: ftp, athleteMaxHr: maxHr);
        return CompletedRide(
          date: a.start.toLocal(),
          workoutId: '$stravaIdPrefix${a.id}',
          category: a.isRide
              ? categoryForIntensity(load.intensity)
              : WorkoutCategory.endurance,
          durationSec: a.movingSec,
          tss: double.parse(load.tss.toStringAsFixed(1)),
        );
      }(),
  ];
}

/// Führt den eigenen Verlauf mit Strava-Fahrten zusammen. Eine Strava-
/// Aktivität, die höchstens 15 Minuten neben einer eigenen Fahrt beginnt,
/// ist dieselbe Fahrt (z. B. von Kellerkind hochgeladen) und fällt weg.
TrainingHistory combineWithStrava(
  TrainingHistory own,
  List<CompletedRide> strava,
) {
  const window = Duration(minutes: 15);
  final ownTimes = own.rides.map((r) => r.date).toList();
  final extra = strava.where(
    (s) => !ownTimes.any((t) => t.difference(s.date).abs() <= window),
  );
  return TrainingHistory([...own.rides, ...extra]);
}
