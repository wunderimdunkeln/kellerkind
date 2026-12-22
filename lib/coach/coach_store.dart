/// Lokaler Speicher des Beraters: zuletzt gewähltes Ziel und Zeit sowie die
/// von Strava geladenen Aktivitäten. Liegt bewusst nicht im synchronisierten
/// Profil, damit der Cloud-Verlauf schlank bleibt.
library;

import 'dart:convert';
import 'dart:io';

import 'goals.dart';
import 'strava_history.dart';

class CoachStore {
  CoachStore({
    this.goal = TrainingGoal.ftp,
    this.minutes = 60,
    List<StravaActivity>? activities,
    this.lastStravaSync,
    this.dataVersion = currentDataVersion,
  }) : activities = activities ?? [];

  /// 2: Aktivitäten enthalten Strecke, Höhenmeter und Geschwindigkeit
  /// (für das Fahrprofil). Ältere Daten werden einmal komplett neu geladen.
  static const currentDataVersion = 2;
  int dataVersion;

  TrainingGoal goal;
  int minutes;
  List<StravaActivity> activities;
  DateTime? lastStravaSync;

  /// So weit zurück wird beim ersten Mal geladen und aufbewahrt.
  static const keepDays = 180;

  /// Ab wann beim nächsten Abgleich geladen werden muss.
  DateTime syncFrom(DateTime now) {
    final oldest = now.subtract(const Duration(days: keepDays));
    if (activities.isEmpty) return oldest;
    // Gespeichert, bevor Strecke und Geschwindigkeit mitkamen: einmal alles
    // neu laden, damit das Fahrprofil seine Daten hat.
    if (dataVersion < currentDataVersion) return oldest;
    final newest = activities
        .map((a) => a.start)
        .reduce((a, b) => a.isAfter(b) ? a : b);
    // Einen Tag Überlappung, falls Strava eine Fahrt verspätet verarbeitet.
    final from = newest.subtract(const Duration(days: 1));
    return from.isBefore(oldest) ? oldest : from;
  }

  /// Übernimmt neu geladene Aktivitäten (nach ID, neue Version gewinnt) und
  /// verwirft alles, was älter als [keepDays] ist.
  void mergeActivities(Iterable<StravaActivity> fresh, DateTime now) {
    final byId = {for (final a in activities) a.id: a};
    for (final a in fresh) {
      byId[a.id] = a;
    }
    final oldest = now.subtract(const Duration(days: keepDays));
    activities = byId.values.where((a) => a.start.isAfter(oldest)).toList()
      ..sort((a, b) => a.start.compareTo(b.start));
    lastStravaSync = now;
    dataVersion = currentDataVersion;
  }

  Map<String, dynamic> toJson() => {
    'version': dataVersion,
    'goal': goal.name,
    'minutes': minutes,
    if (lastStravaSync != null)
      'lastStravaSync': lastStravaSync!.toUtc().toIso8601String(),
    'stravaActivities': [for (final a in activities) a.toJson()],
  };

  factory CoachStore.fromJson(Map<String, dynamic> j) => CoachStore(
    goal: TrainingGoal.values.asNameMap()[j['goal']] ?? TrainingGoal.ftp,
    minutes: (j['minutes'] as num?)?.toInt() ?? 60,
    lastStravaSync: DateTime.tryParse('${j['lastStravaSync']}'),
    dataVersion: (j['version'] as num?)?.toInt() ?? 1,
    activities: [
      for (final a in (j['stravaActivities'] as List?) ?? const [])
        StravaActivity.fromApi(a as Map<String, dynamic>),
    ],
  );

  static Future<CoachStore> load(File file) async {
    if (!await file.exists()) return CoachStore();
    try {
      return CoachStore.fromJson(
        jsonDecode(await file.readAsString()) as Map<String, dynamic>,
      );
    } on Object {
      return CoachStore(); // beschädigte Datei: neu anfangen
    }
  }

  Future<void> save(File file) async {
    await file.parent.create(recursive: true);
    await file.writeAsString(jsonEncode(toJson()), flush: true);
  }
}
