/// Trainingsverlauf: absolvierte Einheiten, Fitness/Ermüdung/Form und
/// Fortschrittsstufen je Kategorie.
library;

import 'dart:math' as math;

import '../workouts/workout.dart';
import 'rpe.dart';

/// Wie sich eine Einheit angefühlt hat (Abfrage nach dem Training).
enum RideFeeling {
  easy('Leicht'),
  moderate('Machbar'),
  hard('Hart'),
  allOut('Am Limit'),
  failed('Abgebrochen');

  const RideFeeling(this.label);
  final String label;
}

/// Eine absolvierte Einheit.
class CompletedRide {
  const CompletedRide({
    required this.date,
    required this.category,
    required this.durationSec,
    required this.tss,
    this.workoutId,
    this.level,
    this.feeling,
    this.rpe,
    this.liked,
    this.ftp,
    this.testFtp,
    this.testFtpAccepted = false,
  });

  final DateTime date;
  final String? workoutId;
  final WorkoutCategory category;
  final int durationSec;
  final double tss;

  /// Schwierigkeitsstufe des gefahrenen Workouts (1–10), falls bekannt.
  final double? level;
  final RideFeeling? feeling;

  /// Wie anstrengend sich die Einheit angefühlt hat, 1–10 (Session-RPE).
  /// Ist sie angegeben, rechnet der Fortschritt damit statt mit [feeling];
  /// nur [RideFeeling.failed] (abgebrochen) gilt weiter.
  final int? rpe;

  /// Bewertung des Workouts: true = gut, false = schlecht, null = keine.
  final bool? liked;

  /// FTP in Watt, mit der gefahren wurde, falls bekannt.
  final int? ftp;

  /// Bei einem FTP-Test: die daraus berechnete FTP in Watt.
  final int? testFtp;

  /// Ob der Nutzer [testFtp] ins Profil übernommen hat.
  final bool testFtpAccepted;

  CompletedRide copyWith({
    RideFeeling? feeling,
    int? rpe,
    bool? testFtpAccepted,
  }) => CompletedRide(
    date: date,
    workoutId: workoutId,
    category: category,
    durationSec: durationSec,
    tss: tss,
    level: level,
    feeling: feeling ?? this.feeling,
    rpe: rpe ?? this.rpe,
    liked: liked,
    ftp: ftp,
    testFtp: testFtp,
    testFtpAccepted: testFtpAccepted ?? this.testFtpAccepted,
  );

  /// Dieselbe Einheit mit neuer Bewertung; null nimmt sie zurück.
  CompletedRide rated(bool? liked) => CompletedRide(
    date: date,
    workoutId: workoutId,
    category: category,
    durationSec: durationSec,
    tss: tss,
    level: level,
    feeling: feeling,
    rpe: rpe,
    liked: liked,
    ftp: ftp,
    testFtp: testFtp,
    testFtpAccepted: testFtpAccepted,
  );

  bool get isHard =>
      hardCategories.contains(category) && feeling != RideFeeling.failed;

  Map<String, dynamic> toJson() => {
    'date': date.toIso8601String(),
    if (workoutId != null) 'workoutId': workoutId,
    'category': category.name,
    'durationSec': durationSec,
    'tss': tss,
    if (level != null) 'level': level,
    if (feeling != null) 'feeling': feeling!.name,
    if (rpe != null) 'rpe': rpe,
    if (liked != null) 'liked': liked,
    if (ftp != null) 'ftp': ftp,
    if (testFtp != null) 'testFtp': testFtp,
    if (testFtpAccepted) 'testFtpAccepted': true,
  };

  factory CompletedRide.fromJson(Map<String, dynamic> j) => CompletedRide(
    date: DateTime.parse(j['date'] as String),
    workoutId: j['workoutId'] as String?,
    category: WorkoutCategory.parse(j['category'] as String),
    durationSec: (j['durationSec'] as num).toInt(),
    tss: (j['tss'] as num).toDouble(),
    level: (j['level'] as num?)?.toDouble(),
    feeling: j['feeling'] == null
        ? null
        : RideFeeling.values.byName(j['feeling'] as String),
    rpe: (j['rpe'] as num?)?.toInt().clamp(1, 10),
    liked: j['liked'] as bool?,
    ftp: (j['ftp'] as num?)?.toInt(),
    testFtp: (j['testFtp'] as num?)?.toInt(),
    testFtpAccepted: j['testFtpAccepted'] == true,
  );
}

/// Kategorien, die als intensive Einheit zählen.
const hardCategories = {
  WorkoutCategory.sweetspot,
  WorkoutCategory.threshold,
  WorkoutCategory.overunder,
  WorkoutCategory.vo2max,
  WorkoutCategory.anaerobic,
  WorkoutCategory.sprint,
  WorkoutCategory.test,
};

/// Kalendertag als fortlaufende Nummer, unabhängig von Uhrzeit und Sommerzeit.
int _dayIndex(DateTime d) =>
    DateTime.utc(d.year, d.month, d.day).millisecondsSinceEpoch ~/ 86400000;
int _daysBetween(DateTime a, DateTime b) => _dayIndex(b) - _dayIndex(a);

/// Fitness (CTL, 42 Tage), Ermüdung (ATL, 7 Tage) und Form (TSB) nach dem
/// Impulse-Response-Modell, wie es TrainingPeaks verwendet.
class LoadState {
  const LoadState(this.fitness, this.fatigue);
  final double fitness;
  final double fatigue;

  /// Form am Morgen des Stichtags (vor dessen Training).
  double get form => fitness - fatigue;
}

class TrainingHistory {
  TrainingHistory(Iterable<CompletedRide> rides)
    : rides = List.unmodifiable(
        rides.toList()..sort((a, b) => a.date.compareTo(b.date)),
      );

  final List<CompletedRide> rides;

  /// Alle FTP-Tests mit Ergebnis, älteste zuerst.
  List<CompletedRide> get ftpTests =>
      rides.where((r) => r.testFtp != null).toList();

  /// Fitness, Ermüdung und Form am Morgen von [today].
  LoadState loadOn(DateTime today) {
    if (rides.isEmpty) return const LoadState(0, 0);
    final start = rides.first.date;
    final end = today;
    final daily = <int, double>{};
    for (final r in rides) {
      final i = _daysBetween(start, r.date);
      daily[i] = (daily[i] ?? 0) + r.tss;
    }
    var ctl = 0.0, atl = 0.0;
    final days = _daysBetween(start, end);
    for (var i = 0; i < days; i++) {
      final t = daily[i] ?? 0;
      ctl += (t - ctl) / 42;
      atl += (t - atl) / 7;
    }
    return LoadState(ctl, atl);
  }

  /// Einheiten in den [days] Tagen vor [today] (heute nicht mitgezählt).
  List<CompletedRide> within(DateTime today, int days) {
    return rides.where((r) {
      final d = _daysBetween(r.date, today);
      return d >= 1 && d <= days;
    }).toList();
  }

  /// Bereits heute gefahrene Einheiten.
  List<CompletedRide> on(DateTime today) =>
      rides.where((r) => _daysBetween(r.date, today) == 0).toList();

  /// Anzahl aufeinanderfolgender Tage mit intensiver Einheit direkt vor [today].
  int hardDayStreak(DateTime today) {
    var n = 0;
    for (var d = 1; d <= 7; d++) {
      final hard = rides.any(
        (r) => _daysBetween(r.date, today) == d && r.isHard,
      );
      if (!hard) break;
      n++;
    }
    return n;
  }

  /// Tage seit der letzten Einheit der Kategorie, null wenn nie.
  int? daysSince(WorkoutCategory c, DateTime today) {
    for (final r in rides.reversed) {
      if (r.category == c && !r.date.isAfter(today)) {
        return _daysBetween(r.date, today);
      }
    }
    return null;
  }

  /// Workout-IDs der letzten [days] Tage, um Wiederholungen zu vermeiden.
  Set<String> recentWorkoutIds(DateTime today, int days) =>
      within(today, days).map((r) => r.workoutId).whereType<String>().toSet();

  /// Letzte Bewertung je Workout-ID: true = gut, false = schlecht.
  Map<String, bool> get ratings => {
    for (final r in rides)
      if ((r.workoutId, r.liked) case (final id?, final liked?)) id: liked,
  };

  /// Fortschrittsstufen je Kategorie, aus dem ganzen Verlauf nachgerechnet.
  ProgressionLevels levels(DateTime today) {
    final p = ProgressionLevels();
    DateTime? last;
    for (final r in rides) {
      if (r.date.isAfter(today)) break;
      if (last != null) p.decay(_daysBetween(last, r.date));
      p.apply(r);
      last = r.date;
    }
    if (last != null) p.decay(_daysBetween(last, today));
    return p;
  }

  /// Wie sich die letzten Einheiten mit RPE-Angabe im Vergleich zum
  /// Erwarteten angefühlt haben: mittlere Abweichung (positiv = härter als
  /// erwartet) der höchstens [maxRides] letzten Einheiten in den [days] Tagen
  /// vor [today]. null bei weniger als [minRides] solchen Einheiten.
  ({double deviation, int count})? rpeTrend(
    DateTime today, {
    int days = 7,
    int maxRides = 3,
    int minRides = 2,
  }) {
    final p = ProgressionLevels();
    final devs = <double>[];
    DateTime? last;
    for (final r in rides) {
      final d = _daysBetween(r.date, today);
      if (d < 1) break;
      if (last != null) p.decay(_daysBetween(last, r.date));
      final rpe = r.rpe;
      if (rpe != null && d <= days && r.feeling != RideFeeling.failed) {
        devs.add(rpe - p.expectedRpeFor(r));
      }
      p.apply(r);
      last = r.date;
    }
    if (devs.length < minRides) return null;
    final recent = devs.sublist(
      devs.length > maxRides ? devs.length - maxRides : 0,
    );
    return (
      deviation: recent.reduce((a, b) => a + b) / recent.length,
      count: recent.length,
    );
  }

  Map<String, dynamic> toJson() => {
    'rides': rides.map((r) => r.toJson()).toList(),
  };

  factory TrainingHistory.fromJson(Map<String, dynamic> j) => TrainingHistory(
    ((j['rides'] as List?) ?? const []).map(
      (e) => CompletedRide.fromJson(e as Map<String, dynamic>),
    ),
  );
}

/// Was der Fahrer in jeder Kategorie aktuell schafft (Stufe 1–10).
///
/// Steigt nach geschafften Einheiten über der eigenen Stufe, und zwar umso
/// mehr, je leichter sie sich angefühlt haben. Sinkt nach Abbrüchen und
/// langsam, wenn eine Kategorie länger nicht trainiert wurde.
class ProgressionLevels {
  ProgressionLevels([Map<WorkoutCategory, double>? start])
    : _levels = {...?start};

  /// Startwert für Kategorien ohne Verlauf.
  static const initial = 3.0;

  final Map<WorkoutCategory, double> _levels;

  double of(WorkoutCategory c) => _levels[c] ?? initial;

  bool hasData(WorkoutCategory c) => _levels.containsKey(c);

  /// Erwartete RPE für [r] bei den aktuellen Stufen.
  double expectedRpeFor(CompletedRide r) => expectedRpe(
    r.category,
    rideLevel: r.level,
    ownLevel: r.level == null ? null : of(r.category),
  );

  /// Das Gefühl, mit dem [r] in den Fortschritt eingeht: aus der RPE, wenn
  /// angegeben, sonst die direkte Angabe.
  RideFeeling? feelingOf(CompletedRide r) {
    final rpe = r.rpe;
    if (rpe == null || r.feeling == RideFeeling.failed) return r.feeling;
    return feelingFromRpe(rpe, expectedRpeFor(r));
  }

  void apply(CompletedRide r) {
    final rideLevel = r.level;
    if (rideLevel == null || r.category == WorkoutCategory.test) return;
    final cur = of(r.category);
    final diff = rideLevel - cur;
    double next;
    switch (feelingOf(r)) {
      case RideFeeling.failed:
        next = math.min(cur, rideLevel) - 0.3;
      case RideFeeling.allOut:
        next = diff > 0 ? cur + diff * 0.6 : cur;
      case RideFeeling.hard:
        next = diff > 0 ? cur + diff * 0.8 + 0.1 : cur + 0.05;
      case RideFeeling.moderate:
      case null:
        next = diff > 0
            ? rideLevel + 0.1
            : cur + math.max(0.0, 0.2 + diff * 0.1);
      case RideFeeling.easy:
        next = diff > 0
            ? rideLevel + 0.3
            : cur + math.max(0.0, 0.3 + diff * 0.1);
    }
    _levels[r.category] = next.clamp(1.0, 10.0);
  }

  /// Nach 10 Tagen ohne Training sinken alle Stufen um 0,1 je Woche.
  void decay(int days) {
    if (days <= 10) return;
    final drop = (days - 10) / 7 * 0.1;
    for (final k in _levels.keys.toList()) {
      _levels[k] = math.max(1.0, _levels[k]! - drop);
    }
  }

  Map<WorkoutCategory, double> toMap() => Map.unmodifiable(_levels);
}
