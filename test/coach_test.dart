import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kellerkind/builder/workout_draft.dart';
import 'package:kellerkind/coach/coach.dart';
import 'package:kellerkind/coach/generator.dart';
import 'package:kellerkind/coach/goals.dart';
import 'package:kellerkind/coach/history.dart';
import 'package:kellerkind/workouts/workout.dart';

List<Workout> _library() => [
  for (final f in [
    'assets/workouts/kellerkind.json',
    'assets/workouts/domestique.json',
  ])
    ...parseWorkoutFile(
      jsonDecode(File(f).readAsStringSync()) as Map<String, dynamic>,
    ),
];

final _today = DateTime(2026, 12, 18, 17);

CompletedRide _ride(
  int daysAgo,
  WorkoutCategory c,
  double tss, {
  double? level,
  RideFeeling? feeling,
  String? id,
  int minutes = 60,
}) => CompletedRide(
  date: _today.subtract(Duration(days: daysAgo)),
  category: c,
  durationSec: minutes * 60,
  tss: tss,
  level: level,
  feeling: feeling,
  workoutId: id,
);

void _checkCues(Workout w) {
  for (var i = 1; i < w.cues.length; i++) {
    final a = w.cues[i - 1], b = w.cues[i];
    expect(
      a.atSec + a.durationSec <= b.atSec,
      isTrue,
      reason: '${w.id}: "${a.text}" überlappt "${b.text}"',
    );
  }
  expect(w.cues.last.atSec < w.durationSec, isTrue);
}

void main() {
  final library = _library();
  final coach = Coach(library);

  group('Schwierigkeitsstufen', () {
    test('längere Schwellenblöcke sind schwerer', () {
      final s = coach.scale;
      final kk = {for (final w in library) w.id: w};
      expect(
        s.level(kk['kk-schwelle-2x20']!),
        greaterThan(s.level(kk['kk-overunder-3x9']!) - 3),
      );
      expect(
        s.level(kk['kk-helgerud-4x4']!),
        greaterThan(s.level(kk['kk-openers']!)),
      );
    });

    test('Stufen liegen zwischen 1 und 10', () {
      for (final w in library.take(300)) {
        final l = coach.levelOf(w);
        expect(l, inInclusiveRange(1.0, 10.0));
      }
    });
  });

  group('Generator', () {
    final gen = WorkoutGenerator(coach.scale);

    for (final c in WorkoutCategory.values.where(
      (c) => c != WorkoutCategory.test,
    )) {
      for (final m in [30, 45, 60, 90]) {
        test('${c.label} $m Minuten', () {
          final w = gen.build(c, m, 5);
          expect(w.durationSec, m * 60);
          expect(w.category, anyOf(c, WorkoutCategory.endurance));
          expect(w.cues, isNotEmpty);
          expect(w.tss, greaterThan(0));
          _checkCues(w);
        });
      }
    }

    test('höhere Ziel-Stufe ergibt schwereres Workout', () {
      final easy = gen.build(WorkoutCategory.sweetspot, 120, 2);
      final hard = gen.build(WorkoutCategory.sweetspot, 120, 8);
      expect(coach.scale.level(hard), greaterThan(coach.scale.level(easy) + 3));
      expect(coach.scale.level(hard), closeTo(8, 1));
    });

    test('Over-Under wechselt zwischen unter und über der Schwelle', () {
      final w = gen.build(WorkoutCategory.overunder, 60, 5);
      final work = w.segments
          .where((s) => s.kind == SegmentKind.work && s.powerStart! > 0.8)
          .toList();
      expect(work.any((s) => s.powerStart! < 1), isTrue);
      expect(work.any((s) => s.powerStart! > 1), isTrue);
    });

    test('TSS passt zur Bibliotheksberechnung', () {
      final kk = library.firstWhere((w) => w.id == 'kk-sweetspot-3x12');
      expect(estimateLoad(kk.segments).$1, closeTo(kk.tss!, 1));
    });
  });

  group('Verlauf', () {
    test('Fitness, Ermüdung und Form', () {
      final h = TrainingHistory([
        for (var d = 1; d <= 60; d++) _ride(d, WorkoutCategory.endurance, 60),
      ]);
      final l = h.loadOn(_today);
      expect(l.fitness, greaterThan(40));
      expect(l.fatigue, closeTo(60, 1));
      expect(l.form, lessThan(0));
    });

    test('harte Tage in Folge', () {
      final h = TrainingHistory([
        _ride(1, WorkoutCategory.vo2max, 70),
        _ride(2, WorkoutCategory.threshold, 80),
        _ride(4, WorkoutCategory.sweetspot, 70),
      ]);
      expect(h.hardDayStreak(_today), 2);
    });

    test(
      'Stufe steigt nach geschafften und sinkt nach abgebrochenen Einheiten',
      () {
        final up = TrainingHistory([
          _ride(
            5,
            WorkoutCategory.threshold,
            80,
            level: 3,
            feeling: RideFeeling.moderate,
          ),
          _ride(
            2,
            WorkoutCategory.threshold,
            80,
            level: 4,
            feeling: RideFeeling.hard,
          ),
        ]).levels(_today);
        expect(up.of(WorkoutCategory.threshold), greaterThan(3.5));

        final down = TrainingHistory([
          _ride(
            5,
            WorkoutCategory.vo2max,
            60,
            level: 5,
            feeling: RideFeeling.moderate,
          ),
          _ride(
            2,
            WorkoutCategory.vo2max,
            60,
            level: 6,
            feeling: RideFeeling.failed,
          ),
        ]).levels(_today);
        expect(down.of(WorkoutCategory.vo2max), lessThan(5.1));
      },
    );

    test('lange Pause senkt Stufen', () {
      final h = TrainingHistory([
        _ride(
          60,
          WorkoutCategory.sweetspot,
          70,
          level: 6,
          feeling: RideFeeling.moderate,
        ),
      ]);
      expect(h.levels(_today).of(WorkoutCategory.sweetspot), lessThan(6));
    });

    test('JSON hin und zurück', () {
      final h = TrainingHistory([
        _ride(
          1,
          WorkoutCategory.tempo,
          50,
          level: 3.2,
          feeling: RideFeeling.easy,
          id: 'x',
        ).rated(false),
      ]);
      final back = TrainingHistory.fromJson(
        jsonDecode(jsonEncode(h.toJson())) as Map<String, dynamic>,
      );
      expect(back.rides.single.feeling, RideFeeling.easy);
      expect(back.rides.single.level, 3.2);
      expect(back.rides.single.liked, isFalse);
      expect(back.rides.single.category, WorkoutCategory.tempo);
    });
  });

  group('Coach', () {
    SessionRequest req(
      int min,
      RecoveryState r,
      TrainingGoal g, {
      WorkoutCategory? c,
    }) => SessionRequest(
      availableMinutes: min,
      recovery: r,
      goal: g,
      date: _today,
      category: c,
    );

    test(
      'ohne Verlauf: Vorschlag passt in die Zeit, FTP-Test als Alternative',
      () {
        final plan = coach.suggest(
          req(60, RecoveryState.normal, TrainingGoal.ftp),
          TrainingHistory([]),
        );
        expect(plan.primary.workout.durationSec, lessThanOrEqualTo(62 * 60));
        expect(plan.readiness, Readiness.normal);
        expect(
          plan.alternatives.any((a) => a.kind == SuggestionKind.test),
          isTrue,
        );
        expect(plan.primary.reasons, isNotEmpty);
      },
    );

    test('erschöpft und harte Tage: nur Regeneration', () {
      final h = TrainingHistory([
        _ride(1, WorkoutCategory.vo2max, 90),
        _ride(2, WorkoutCategory.threshold, 100),
      ]);
      final plan = coach.suggest(
        req(60, RecoveryState.exhausted, TrainingGoal.ftp),
        h,
      );
      expect(plan.readiness, Readiness.rest);
      expect(plan.primary.workout.category, WorkoutCategory.recovery);
    });

    test('nach hartem Tag kommt keine harte Einheit', () {
      final h = TrainingHistory([_ride(1, WorkoutCategory.threshold, 90)]);
      final plan = coach.suggest(
        req(60, RecoveryState.normal, TrainingGoal.ftp),
        h,
      );
      expect(hardCategories.contains(plan.primary.workout.category), isFalse);
    });

    test('fehlende Kategorie des Ziels wird bevorzugt', () {
      final h = TrainingHistory([
        _ride(3, WorkoutCategory.endurance, 50),
        _ride(5, WorkoutCategory.endurance, 50),
        _ride(7, WorkoutCategory.endurance, 50),
        _ride(9, WorkoutCategory.endurance, 50),
      ]);
      final plan = coach.suggest(
        req(60, RecoveryState.normal, TrainingGoal.climbing),
        h,
      );
      expect(plan.primary.workout.category, isNot(WorkoutCategory.endurance));
    });

    test('Wunschkategorie wird respektiert', () {
      final plan = coach.suggest(
        req(
          45,
          RecoveryState.fresh,
          TrainingGoal.baseFitness,
          c: WorkoutCategory.vo2max,
        ),
        TrainingHistory([]),
      );
      expect(plan.primary.workout.category, WorkoutCategory.vo2max);
      expect(plan.primary.workout.durationSec, lessThanOrEqualTo(47 * 60));
    });

    test('Ziel-Stufe folgt dem Fortschritt', () {
      final h = TrainingHistory([
        for (var i = 0; i < 6; i++)
          _ride(
            30 - i * 4,
            WorkoutCategory.sweetspot,
            70,
            level: 3.0 + i * 0.6,
            feeling: RideFeeling.moderate,
          ),
      ]);
      final lvl = h.levels(_today).of(WorkoutCategory.sweetspot);
      final plan = coach.suggest(
        req(
          75,
          RecoveryState.normal,
          TrainingGoal.ftp,
          c: WorkoutCategory.sweetspot,
        ),
        h,
      );
      expect(plan.primary.level, closeTo(lvl + 0.5, 1.0));
    });

    test('kaum geschlafen bremst auch bei normalem Gefühl', () {
      final plan = coach.suggest(
        SessionRequest(
          availableMinutes: 60,
          recovery: RecoveryState.normal,
          sleep: SleepQuality.veryPoor,
          goal: TrainingGoal.ftp,
          date: _today,
        ),
        TrainingHistory([]),
      );
      expect(plan.readiness, Readiness.recover);
      expect(hardCategories.contains(plan.primary.workout.category), isFalse);
      expect(plan.primary.reasons.join(' '), contains('geschlafen'));
    });

    test('immer genau ein erzeugtes Workout, das in die Zeit passt', () {
      var slowest = 0;
      for (final m in [15, 30, 45, 60, 90, 120]) {
        for (final r in RecoveryState.values) {
          for (final c in [
            null,
            ...WorkoutCategory.values.where((c) => c != WorkoutCategory.test),
          ]) {
            final clock = Stopwatch()..start();
            final plan = coach.suggest(
              req(m, r, TrainingGoal.ftp, c: c),
              TrainingHistory([]),
            );
            if (clock.elapsedMilliseconds > slowest) {
              slowest = clock.elapsedMilliseconds;
            }
            final gen = [
              plan.primary,
              ...plan.alternatives,
            ].where((s) => s.generated).toList();
            expect(gen, hasLength(1), reason: '$m ${r.name} ${c?.name}');
            final w = gen.single.workout;
            expect(w.durationSec, m * 60);
            expect(isGenerated(w), isTrue);
            _checkCues(w);
          }
        }
      }
      // ignore: avoid_print
      print('langsamster Vorschlag: $slowest ms');
    });

    group('Bewertung und erzeugte Workouts', () {
      final request = req(
        60,
        RecoveryState.normal,
        TrainingGoal.ftp,
        c: WorkoutCategory.sweetspot,
      );
      Suggestion generatedIn(CoachPlan p) =>
          [p.primary, ...p.alternatives].singleWhere((s) => s.generated);
      CompletedRide rated(String id, {bool? liked, int daysAgo = 30}) =>
          _ride(daysAgo, WorkoutCategory.sweetspot, 60, id: id).rated(liked);

      test('am selben Tag derselbe Vorschlag, mit fester ID', () {
        final a = generatedIn(coach.suggest(request, TrainingHistory([])));
        final b = generatedIn(
          Coach(library).suggest(request, TrainingHistory([])),
        );
        expect(a.workout.id, b.workout.id);
        expect(a.workout.id, matches(r'^gen-sweetspot-60-[0-9a-f]{16}$'));
      });

      test('schlecht bewertete kommen nicht wieder', () {
        final plan = coach.suggest(request, TrainingHistory([]));
        final lib = plan.primary.workout;
        final gen = generatedIn(plan).workout;
        expect(lib.id, isNot(gen.id));
        final next = coach.suggest(
          request,
          TrainingHistory([
            rated(lib.id, liked: false),
            rated(gen.id, liked: false),
          ]),
        );
        final ids = [
          next.primary,
          ...next.alternatives,
        ].map((s) => s.workout.id);
        expect(ids, isNot(contains(lib.id)));
        expect(ids, isNot(contains(gen.id)));
        // Die letzte Bewertung zählt, eine Fahrt ohne ändert nichts.
        final h = TrainingHistory([
          rated('x', liked: false),
          rated('x', liked: true, daysAgo: 20),
          rated('x', daysAgo: 10),
        ]);
        expect(h.ratings, {'x': true});
      });

      test('gespeicherte: nicht als neu, aber aus der Bibliothek', () {
        final gen = generatedIn(coach.suggest(request, TrainingHistory([])))
            .workout;
        final saved = WorkoutDraft.ofGenerated(gen).build();
        final plan = coach.suggest(
          request,
          TrainingHistory([rated(gen.id, liked: true)]),
          saved: [saved],
        );
        expect(generatedIn(plan).workout.id, isNot(gen.id));
        final all = [plan.primary, ...plan.alternatives];
        final again = all.where((s) => s.workout.id == gen.id);
        expect(again.every((s) => !s.generated), isTrue);
      });

      test('auch nach vielen Fahrten gibt es noch einen Vorschlag', () {
        for (final c in [WorkoutCategory.recovery, WorkoutCategory.sweetspot]) {
          final r = req(45, RecoveryState.normal, TrainingGoal.ftp, c: c);
          final saved = <Workout>[];
          for (var i = 0; i < 25; i++) {
            final g = generatedIn(
              coach.suggest(r, TrainingHistory([]), saved: saved),
            ).workout;
            if (saved.every((w) => w.id != g.id)) saved.add(g);
          }
          expect(saved.length, greaterThan(5), reason: c.name);
        }
      });
    });

    test('Beispielausgabe', () {
      final h = TrainingHistory([
        _ride(1, WorkoutCategory.endurance, 55),
        _ride(
          3,
          WorkoutCategory.sweetspot,
          70,
          level: 4.5,
          feeling: RideFeeling.hard,
        ),
        _ride(5, WorkoutCategory.endurance, 60),
        _ride(
          6,
          WorkoutCategory.threshold,
          80,
          level: 3.5,
          feeling: RideFeeling.moderate,
        ),
      ]);
      for (final r in [RecoveryState.fresh, RecoveryState.tired]) {
        final plan = coach.suggest(req(60, r, TrainingGoal.ftp), h);
        // ignore: avoid_print
        print('--- ${r.label}: ${plan.readiness.label} — ${plan.summary}');
        for (final s in [plan.primary, ...plan.alternatives]) {
          // ignore: avoid_print
          print(
            '${s.kind.label} | ${s.workout.name} | Stufe ${s.level.toStringAsFixed(1)} | '
            '${s.workout.durationSec ~/ 60} min | TSS ${s.workout.tss} | ${s.generated ? 'erzeugt' : s.workout.source.name}\n   ${s.reasons.join('\n   ')}',
          );
        }
      }
      final g = coach.generator.build(WorkoutCategory.vo2max, 50, 5);
      for (final c in g.cues) {
        // ignore: avoid_print
        print(
          '${c.atSec ~/ 60}:${(c.atSec % 60).toString().padLeft(2, '0')} ${c.text}',
        );
      }
    });
  });
}
