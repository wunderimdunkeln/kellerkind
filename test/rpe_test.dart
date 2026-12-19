import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kellerkind/account/rider_profile.dart';
import 'package:kellerkind/coach/coach.dart';
import 'package:kellerkind/coach/goals.dart';
import 'package:kellerkind/coach/history.dart';
import 'package:kellerkind/coach/rpe.dart';
import 'package:kellerkind/workouts/workout.dart';

final _today = DateTime(2026, 12, 18, 17);

CompletedRide _ride(
  int daysAgo,
  WorkoutCategory c, {
  double tss = 60,
  double? level,
  int? rpe,
  RideFeeling? feeling,
  String? id,
}) => CompletedRide(
  date: _today.subtract(Duration(days: daysAgo)),
  category: c,
  durationSec: 3600,
  tss: tss,
  level: level,
  rpe: rpe,
  feeling: feeling,
  workoutId: id,
);

void main() {
  group('RPE', () {
    test('erwartete RPE steigt mit Kategorie und Stufe über der eigenen', () {
      expect(
        expectedRpe(WorkoutCategory.vo2max),
        greaterThan(expectedRpe(WorkoutCategory.endurance)),
      );
      expect(
        expectedRpe(WorkoutCategory.threshold, rideLevel: 6, ownLevel: 4),
        closeTo(7.8, 1e-9),
      );
    });

    test('Abweichung wird zum Gefühl', () {
      expect(feelingFromRpe(4, 6), RideFeeling.easy);
      expect(feelingFromRpe(6, 6), RideFeeling.moderate);
      expect(feelingFromRpe(7, 6), RideFeeling.hard);
      expect(feelingFromRpe(8, 6), RideFeeling.allOut);
      expect(feelingFromRpe(10, 9.5), RideFeeling.allOut);
    });

    test('leichte RPE hebt die Stufe stärker als harte', () {
      double after(int rpe) => TrainingHistory([
        _ride(2, WorkoutCategory.sweetspot, level: 4, rpe: rpe),
      ]).levels(_today).of(WorkoutCategory.sweetspot);
      expect(after(4), greaterThan(after(6)));
      expect(after(6), greaterThan(after(8)));
    });

    test('abgebrochen gilt trotz RPE', () {
      final l = TrainingHistory([
        _ride(
          2,
          WorkoutCategory.vo2max,
          level: 3,
          rpe: 7,
          feeling: RideFeeling.failed,
        ),
      ]).levels(_today);
      expect(l.of(WorkoutCategory.vo2max), lessThan(3));
    });

    test('Trend über die letzten Einheiten', () {
      final h = TrainingHistory([
        _ride(5, WorkoutCategory.endurance, rpe: 7),
        _ride(3, WorkoutCategory.tempo, rpe: 8),
        _ride(1, WorkoutCategory.endurance, rpe: 6),
        _ride(0, WorkoutCategory.endurance, rpe: 1), // heute: zählt nicht
      ]);
      final t = h.rpeTrend(_today)!;
      expect(t.count, 3);
      expect(t.deviation, closeTo(8 / 3, 1e-9));
      expect(
        TrainingHistory([_ride(1, WorkoutCategory.endurance, rpe: 6)])
            .rpeTrend(_today),
        isNull,
      );
    });

    test('JSON und Zusammenführen behalten die RPE', () {
      final h = TrainingHistory([
        _ride(1, WorkoutCategory.tempo, rpe: 6, id: 'x'),
      ]);
      final back = TrainingHistory.fromJson(
        jsonDecode(jsonEncode(h.toJson())) as Map<String, dynamic>,
      );
      expect(back.rides.single.rpe, 6);

      final bare = TrainingHistory([_ride(1, WorkoutCategory.tempo, id: 'x')]);
      expect(mergeHistories(h, bare).rides.single.rpe, 6);
      expect(mergeHistories(bare, h).rides.single.rpe, 6);
    });
  });

  group('Tagesvorschlag mit RPE', () {
    final library = parseWorkoutFile(
      jsonDecode(File('assets/workouts/kellerkind.json').readAsStringSync())
          as Map<String, dynamic>,
    );
    final coach = Coach(library);
    SessionRequest req() => SessionRequest(
      availableMinutes: 60,
      recovery: RecoveryState.normal,
      goal: TrainingGoal.ftp,
      date: _today,
    );

    test('sehr harte letzte Einheit macht zurückhaltender', () {
      final plan = coach.suggest(
        req(),
        TrainingHistory([_ride(1, WorkoutCategory.endurance, rpe: 9)]),
      );
      expect(plan.readiness, Readiness.easy);
      expect(plan.primary.reasons.join(' '), contains('RPE 9'));
    });

    test('mehrere Einheiten härter als erwartet', () {
      final plan = coach.suggest(
        req(),
        TrainingHistory([
          _ride(4, WorkoutCategory.endurance, rpe: 7),
          _ride(2, WorkoutCategory.endurance, rpe: 6),
        ]),
      );
      expect(plan.readiness, Readiness.easy);
      expect(plan.primary.reasons.join(' '), contains('härter'));
    });

    test('mehrere Einheiten leichter als erwartet', () {
      final plan = coach.suggest(
        req(),
        TrainingHistory([
          _ride(4, WorkoutCategory.tempo, rpe: 3),
          _ride(2, WorkoutCategory.endurance, rpe: 2),
        ]),
      );
      expect(plan.readiness, Readiness.strong);
      expect(plan.primary.reasons.join(' '), contains('leichter'));
    });
  });
}
