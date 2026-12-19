/// Der Trainingsberater: schlägt für heute eine Einheit vor, entweder ein
/// fertiges Workout aus der Bibliothek oder ein individuell erzeugtes.
///
/// Eingaben: verfügbare Zeit, Erholungszustand und Ziel ([SessionRequest])
/// sowie der bisherige Verlauf ([TrainingHistory]).
library;

import 'dart:math' as math;

import '../workouts/workout.dart';
import 'difficulty.dart';
import 'generator.dart';
import 'goals.dart';
import 'history.dart';
import 'rpe.dart';

/// Wie belastbar der Fahrer heute ist.
enum Readiness {
  rest('Ruhetag empfohlen'),
  recover('Erholung'),
  easy('Etwas zurückhaltend'),
  normal('Normal belastbar'),
  strong('Sehr gut erholt');

  const Readiness(this.label);
  final String label;
}

/// Wie anspruchsvoll ein Vorschlag im Verhältnis zur eigenen Stufe ist.
enum SuggestionKind {
  recovery('Erholung'),
  achievable('Machbar'),
  productive('Produktiv'),
  stretch('Herausfordernd'),
  test('FTP-Test');

  const SuggestionKind(this.label);
  final String label;
}

class Suggestion {
  const Suggestion({
    required this.workout,
    required this.level,
    required this.kind,
    required this.generated,
    required this.reasons,
  });

  final Workout workout;

  /// Schwierigkeitsstufe des Workouts (1–10).
  final double level;
  final SuggestionKind kind;

  /// true, wenn das Workout eigens erzeugt wurde und nicht aus der Bibliothek stammt.
  final bool generated;

  /// Begründungen auf Deutsch, für die Anzeige.
  final List<String> reasons;
}

class CoachPlan {
  const CoachPlan({
    required this.readiness,
    required this.load,
    required this.levels,
    required this.primary,
    required this.alternatives,
    required this.summary,
  });

  final Readiness readiness;
  final LoadState load;
  final Map<WorkoutCategory, double> levels;
  final Suggestion primary;
  final List<Suggestion> alternatives;

  /// Ein Satz für die Überschrift.
  final String summary;
}

String _num(double v) => v.toStringAsFixed(1).replaceAll('.', ',');

class Coach {
  Coach(List<Workout> library, {DifficultyScale? scale})
    : library = List.unmodifiable(library),
      scale = scale ?? DifficultyScale.fromWorkouts(library) {
    generator = WorkoutGenerator(this.scale);
    _levelCache = {for (final w in this.library) w.id: this.scale.level(w)};
  }

  final List<Workout> library;
  final DifficultyScale scale;
  late final WorkoutGenerator generator;
  late final Map<String, double> _levelCache;

  /// Stufe eines Workouts (Bibliothek oder erzeugt).
  double levelOf(Workout w) => _levelCache[w.id] ?? scale.level(w);

  /// Ab dieser Fitness (CTL) ist der Verlauf aussagekräftig genug für die Form.
  static const _minFitnessForForm = 15.0;

  CoachPlan suggest(SessionRequest req, TrainingHistory history) {
    final minutes = math.max(15, req.availableMinutes);
    final load = history.loadOn(req.date);
    final levels = history.levels(req.date);
    final streak = history.hardDayStreak(req.date);
    final todayTss = history.on(req.date).fold(0.0, (a, r) => a + r.tss);

    // 1. Belastbarkeit aus Gefühl, Form und den letzten Tagen.
    final why = <String>[];
    var score = req.recovery.score;
    why.add('Du fühlst dich heute ${req.recovery.label.toLowerCase()}.');
    if (req.sleep.score < 0) {
      score += req.sleep.score;
      why.add(
        req.sleep == SleepQuality.veryPoor
            ? 'Du hast kaum geschlafen, daher heute deutlich zurückhaltender.'
            : 'Du hast schlecht geschlafen, daher etwas vorsichtiger.',
      );
    }
    if (load.fitness >= _minFitnessForForm) {
      final f = load.form;
      if (f < -30) {
        score -= 2;
        why.add('Deine Form liegt bei ${_num(f)}: das ist sehr viel Ermüdung.');
      } else if (f < -20) {
        score -= 1;
        why.add('Deine Form liegt bei ${_num(f)}: spürbar ermüdet.');
      } else if (f > 10) {
        score += 1;
        why.add('Deine Form liegt bei ${_num(f)}: du bist ausgeruht.');
      } else {
        why.add(
          'Deine Form liegt bei ${_num(f)}: im normalen Trainingsbereich.',
        );
      }
    }
    if (streak >= 2) {
      score -= 1;
      why.add('Du hattest $streak harte Tage in Folge.');
    }
    // RPE der letzten Einheiten: sehr harte letzte Einheit oder mehrere,
    // die sich deutlich härter/leichter angefühlt haben als erwartet.
    final recentRides = history.within(req.date, 2);
    final lastRpe = recentRides.isEmpty ? null : recentRides.last.rpe;
    var rpePenalty = false;
    if (lastRpe != null && lastRpe >= 9 && streak < 2) {
      score -= 1;
      rpePenalty = true;
      why.add(
        'Deine letzte Einheit war mit RPE $lastRpe sehr anstrengend, daher heute etwas mehr Erholung.',
      );
    }
    final trend = history.rpeTrend(req.date);
    if (trend != null) {
      final dev = trend.deviation;
      if (dev >= rpeTrendThreshold && !rpePenalty) {
        score -= 1;
        why.add(
          'Deine letzten ${trend.count} Einheiten fühlten sich härter an als erwartet (RPE im Schnitt ${_num(dev)} darüber).',
        );
      } else if (dev <= -rpeTrendThreshold) {
        score += 1;
        why.add(
          'Deine letzten ${trend.count} Einheiten fühlten sich leichter an als erwartet (RPE im Schnitt ${_num(-dev)} darunter).',
        );
      }
    }
    if (todayTss >= 40) {
      score -= 1;
      why.add('Du hast heute schon ${todayTss.round()} TSS gesammelt.');
    }
    final readiness = score <= -3
        ? Readiness.rest
        : score == -2
        ? Readiness.recover
        : score == -1
        ? Readiness.easy
        : score == 0
        ? Readiness.normal
        : Readiness.strong;

    // 2. Kategorie wählen.
    final ranked = _rankCategories(req, history, readiness, streak);
    var category = ranked.first.$1;
    final catReason = <String>[ranked.first.$2];
    if (req.category != null) {
      category = req.category!;
      catReason
        ..clear()
        ..add('Du wolltest heute ${category.label} fahren.');
      if (!_allowed(readiness, streak).contains(category)) {
        catReason.add(
          'Bei deiner Tagesform nehmen wir dafür eine leichtere Variante.',
        );
      }
    }

    // 3. Ziel-Stufe nach Belastbarkeit.
    final kind = _kindFor(readiness, category);
    final current = levels.of(category);
    final target = _targetLevel(current, kind, levels.hasData(category));
    final levelReason = levels.hasData(category)
        ? 'Deine Stufe in ${category.label} ist ${_num(current)}, heute ${kind.label.toLowerCase()}: Ziel ${_num(target)}.'
        : 'Für ${category.label} gibt es noch keinen Verlauf, wir starten mit Stufe ${_num(target)}.';

    final recent = history.recentWorkoutIds(req.date, 14);
    final primary = _bestFor(
      category,
      minutes,
      target,
      kind,
      recent,
      reasons: [...why, ...catReason, levelReason],
    );

    // 4. Alternativen: die andere Quelle, eine zweite Kategorie, ggf. FTP-Test.
    final alternatives = <Suggestion>[];
    final otherSource = primary.generated
        ? _fromLibrary(category, minutes, target, kind, recent, [
            ...catReason,
            levelReason,
          ])
        : _generated(category, minutes, target, kind, [
            ...catReason,
            levelReason,
          ]);
    if (otherSource != null) alternatives.add(otherSource);
    if (req.category == null && ranked.length > 1) {
      final (cat2, reason2) = ranked[1];
      final kind2 = _kindFor(readiness, cat2);
      final t2 = _targetLevel(levels.of(cat2), kind2, levels.hasData(cat2));
      alternatives.add(
        _bestFor(cat2, minutes, t2, kind2, recent, reasons: [reason2]),
      );
    }
    final test = _testSuggestion(req, history, readiness, minutes);
    if (test != null) alternatives.add(test);

    final summary = switch (readiness) {
      Readiness.rest => 'Heute wäre ein Ruhetag sinnvoll. Wenn du trotzdem fahren willst: ganz locker.',
      Readiness.recover => 'Heute steht Erholung im Vordergrund.',
      _ =>
        'Heute: ${primary.workout.name} (${kind.label}, $minutes Minuten verfügbar).',
    };

    return CoachPlan(
      readiness: readiness,
      load: load,
      levels: levels.toMap(),
      primary: primary,
      alternatives: alternatives,
      summary: summary,
    );
  }

  Set<WorkoutCategory> _allowed(Readiness r, int streak) => switch (r) {
    Readiness.rest => {WorkoutCategory.recovery},
    Readiness.recover => {WorkoutCategory.recovery, WorkoutCategory.endurance},
    Readiness.easy => {
      WorkoutCategory.recovery,
      WorkoutCategory.endurance,
      WorkoutCategory.tempo,
      WorkoutCategory.sweetspot,
    },
    _ => WorkoutCategory.values.where((c) => c != WorkoutCategory.test).toSet(),
  };

  /// Kategorien nach Bedarf sortiert, jeweils mit Begründung.
  List<(WorkoutCategory, String)> _rankCategories(
    SessionRequest req,
    TrainingHistory h,
    Readiness r,
    int streak,
  ) {
    if (r == Readiness.rest) {
      return [
        (
          WorkoutCategory.recovery,
          'Lockeres Kurbeln hilft beim Erholen mehr als gar nichts.',
        ),
      ];
    }
    if (r == Readiness.recover) {
      return [
        (WorkoutCategory.recovery, 'Erholung ist heute das Produktivste.'),
        (WorkoutCategory.endurance, 'Alternativ ruhige Grundlage ohne Druck.'),
      ];
    }
    final allowed = _allowed(r, streak);
    final weights = Map.of(req.goal.weights)..remove(WorkoutCategory.recovery);
    weights.removeWhere((c, _) => !allowed.contains(c));
    if (weights.isEmpty) weights[WorkoutCategory.endurance] = 1;
    final sum = weights.values.fold(0, (a, b) => a + b);
    final last14 = h.within(req.date, 14);
    final sessions = math.max(6, last14.length + 1);
    final hardYesterday = streak >= 1;

    final scored = <(WorkoutCategory, double, String)>[];
    weights.forEach((c, w) {
      final share = w / sum;
      final planned = share * sessions;
      final done = last14.where((x) => x.category == c).length;
      final since = h.daysSince(c, req.date);
      var s = planned - done + 0.05 * math.min(since ?? 14, 14);
      if (hardYesterday &&
          hardCategories.contains(c) &&
          r != Readiness.strong) {
        s -= 2;
      }
      if (c == WorkoutCategory.endurance && req.availableMinutes < 40) s -= 0.5;
      final plannedText = planned.round().clamp(1, 99);
      var reason =
          '${c.label} gehört zu deinem Ziel "${req.goal.label}": '
          'in den letzten 14 Tagen $done von etwa $plannedText ${plannedText == 1 ? 'Einheit' : 'Einheiten'}.';
      if (hardYesterday &&
          hardCategories.contains(c) &&
          r != Readiness.strong) {
        reason += ' Gestern war schon hart, daher eher heute nicht.';
      } else if (hardYesterday && c == WorkoutCategory.endurance) {
        reason += ' Nach dem harten Tag gestern passt Grundlage gut.';
      }
      scored.add((c, s, reason));
    });
    scored.sort((a, b) => b.$2.compareTo(a.$2));
    return [for (final s in scored) (s.$1, s.$3)];
  }

  SuggestionKind _kindFor(Readiness r, WorkoutCategory c) {
    if (c == WorkoutCategory.recovery) return SuggestionKind.recovery;
    return switch (r) {
      Readiness.rest || Readiness.recover => SuggestionKind.recovery,
      Readiness.easy => SuggestionKind.achievable,
      Readiness.normal => SuggestionKind.productive,
      Readiness.strong => SuggestionKind.stretch,
    };
  }

  double _targetLevel(double current, SuggestionKind kind, bool hasData) {
    final t = switch (kind) {
      SuggestionKind.recovery => current - 1.5,
      SuggestionKind.achievable => current - 0.5,
      SuggestionKind.productive => current + (hasData ? 0.5 : 0),
      SuggestionKind.stretch => current + (hasData ? 1.2 : 0.5),
      SuggestionKind.test => current,
    };
    return t.clamp(1.0, 10.0);
  }

  Suggestion _bestFor(
    WorkoutCategory c,
    int minutes,
    double target,
    SuggestionKind kind,
    Set<String> recent, {
    required List<String> reasons,
  }) {
    final lib = _fromLibrary(c, minutes, target, kind, recent, reasons);
    if (lib != null && (lib.level - target).abs() <= 0.8) return lib;
    return _generated(c, minutes, target, kind, reasons);
  }

  Suggestion? _fromLibrary(
    WorkoutCategory c,
    int minutes,
    double target,
    SuggestionKind kind,
    Set<String> recent,
    List<String> reasons,
  ) {
    final minSec = math.max(15, (minutes * 0.7).round()) * 60;
    final maxSec = (minutes + 2) * 60;
    Workout? best;
    var bestScore = double.infinity;
    for (final w in library) {
      if (w.category != c || w.durationSec < minSec || w.durationSec > maxSec) {
        continue;
      }
      var s =
          (levelOf(w) - target).abs() +
          2 * (minutes * 60 - w.durationSec).abs() / (minutes * 60);
      if (recent.contains(w.id)) s += 2;
      // Eigene Klassiker haben ausführlichere Hinweise.
      if (w.source.name != 'Domestique') s -= 0.2;
      if (s < bestScore) {
        bestScore = s;
        best = w;
      }
    }
    if (best == null) return null;
    final lvl = levelOf(best);
    return Suggestion(
      workout: best,
      level: lvl,
      kind: kind,
      generated: false,
      reasons: [
        ...reasons,
        'Aus der Bibliothek: Stufe ${_num(lvl)}, ${best.durationSec ~/ 60} Minuten.',
        if (recent.contains(best.id)) 'Hinweis: Dieses Workout bist du in den letzten zwei Wochen schon gefahren.',
      ],
    );
  }

  Suggestion _generated(
    WorkoutCategory c,
    int minutes,
    double target,
    SuggestionKind kind,
    List<String> reasons,
  ) {
    final w = generator.build(c, minutes, target);
    final lvl = scale.level(w);
    return Suggestion(
      workout: w,
      level: lvl,
      kind: kind,
      generated: true,
      reasons: [
        ...reasons,
        'Individuell erstellt: Stufe ${_num(lvl)}, passend auf ${w.durationSec ~/ 60} Minuten.',
      ],
    );
  }

  Suggestion? _testSuggestion(
    SessionRequest req,
    TrainingHistory h,
    Readiness r,
    int minutes,
  ) {
    if (r.index < Readiness.normal.index || minutes < 30) return null;
    final since = h.daysSince(WorkoutCategory.test, req.date);
    if (since != null && since < 42) return null;
    final tests =
        library
            .where(
              (w) =>
                  w.category == WorkoutCategory.test &&
                  w.durationSec <= minutes * 60,
            )
            .toList()
          ..sort((a, b) => a.durationSec.compareTo(b.durationSec));
    if (tests.isEmpty) return null;
    return Suggestion(
      workout: tests.first,
      level: levelOf(tests.first),
      kind: SuggestionKind.test,
      generated: false,
      reasons: [
        since == null
            ? 'Du hast noch keinen FTP-Test gemacht. Eine aktuelle FTP macht alle Vorschläge genauer.'
            : 'Dein letzter FTP-Test ist ${since ~/ 7} Wochen her.',
      ],
    );
  }
}
