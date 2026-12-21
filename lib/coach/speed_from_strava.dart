/// Fahrprofil aus Strava: wie schnell der Fahrer bei einer Leistung auf
/// ebener Strecke fährt.
///
/// Strava gibt so ein Profil über die API nicht heraus. Es wird deshalb aus
/// den eigenen Außenfahrten mit Leistungsmesser errechnet: Für jede flache
/// Fahrt ergibt sich aus Durchschnittsleistung und -geschwindigkeit der
/// Luftwiderstand (CdA); der Median über alle Fahrten ist das Profil.
library;

import '../export/speed_profile.dart';
import 'strava_history.dart';

/// Welche Fahrten für das Profil taugen.
class SpeedFitRules {
  SpeedFitRules._();

  /// Nur echte Rennradfahrten draußen (Gravel und MTB rollen schwerer).
  static const sportTypes = {'Ride'};
  static const minDistanceM = 20000.0;

  /// Höchstens so viele Höhenmeter je km, sonst verfälschen Anstiege und
  /// Abfahrten den Schnitt.
  static const maxClimbPerKm = 6.0;
  static const minAvgSpeedMs = 20 / 3.6;
  static const minAvgWatts = 80.0;

  /// Plausible CdA-Werte; Ausreißer (Windschatten, Rückenwind) fallen raus.
  static const minCdA = 0.18;
  static const maxCdA = 0.55;

  /// Darunter bleibt es bei den Standardwerten.
  static const minRides = 3;
}

/// Profil aus den Strava-Aktivitäten, oder Standardwerte, wenn es zu wenige
/// passende Fahrten gibt. [riderKg] ist das Körpergewicht, falls bekannt.
SpeedProfile speedProfileFromStrava(
  Iterable<StravaActivity> activities, {
  double? riderKg,
}) {
  final mass = (riderKg ?? SpeedProfile.defaultRiderKg) + SpeedProfile.bikeKg;
  final values = <double>[];
  for (final a in activities) {
    if (!usableForSpeedProfile(a)) continue;
    final cdA = SpeedProfile.cdAFor(
      watts: a.averageWatts!,
      speedMs: a.averageSpeedMs!,
      massKg: mass,
    );
    if (cdA == null ||
        cdA < SpeedFitRules.minCdA ||
        cdA > SpeedFitRules.maxCdA) {
      continue;
    }
    values.add(cdA);
  }
  if (values.length < SpeedFitRules.minRides) {
    return SpeedProfile.standard(riderKg: riderKg);
  }
  values.sort();
  final mid = values.length ~/ 2;
  final median = values.length.isOdd
      ? values[mid]
      : (values[mid - 1] + values[mid]) / 2;
  return SpeedProfile(cdA: median, massKg: mass, ridesUsed: values.length);
}

/// Außenfahrt mit gemessener Leistung auf weitgehend flacher Strecke.
bool usableForSpeedProfile(StravaActivity a) {
  final dist = a.distanceM, climb = a.elevationGainM;
  final speed = a.averageSpeedMs, watts = a.averageWatts;
  if (a.trainer || !a.deviceWatts) return false;
  if (!SpeedFitRules.sportTypes.contains(a.sportType)) return false;
  if (dist == null || climb == null || speed == null || watts == null) {
    return false;
  }
  return dist >= SpeedFitRules.minDistanceM &&
      climb / (dist / 1000) <= SpeedFitRules.maxClimbPerKm &&
      speed >= SpeedFitRules.minAvgSpeedMs &&
      watts >= SpeedFitRules.minAvgWatts;
}
