import 'package:flutter_test/flutter_test.dart';
import 'package:kellerkind/app_state.dart';
import 'package:kellerkind/coach/history.dart';
import 'package:kellerkind/player/trainer_target.dart';
import 'package:kellerkind/player/workout_player.dart';
import 'package:kellerkind/theme/kellerkind_theme.dart';
import 'package:kellerkind/ui/coach/coach_screen.dart';
import 'package:kellerkind/ui/coach/ride_feedback.dart';
import 'package:kellerkind/ui/library_screen.dart';
import 'package:kellerkind/workouts/workout.dart';
import 'package:material_ui/material_ui.dart';

class _Trainer implements TrainerTarget {
  @override
  bool trainerReady = true;
  @override
  Future<void> setTargetPower(int watts) async {}
  @override
  Future<void> setFreeRide() async {}
}

void main() {
  testWidgets('Startseite öffnet die Workoutbibliothek per Button', (
    tester,
  ) async {
    final app = (await tester.runAsync(() async {
      final a = AppState();
      await a.library;
      return a;
    }))!;
    await tester.binding.setSurfaceSize(const Size(1400, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: kellerkindTheme(),
        home: CoachScreen(
          app: app,
          isHome: true,
          storeFile: () async => null,
          stravaFactory: () async => null,
          clock: () => DateTime(2026, 12, 18, 17),
        ),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Trainingsvorschlag'), findsOneWidget);
    expect(find.textContaining('Kellerkind ·'), findsNothing);

    await tester.tap(find.text('Workoutbibliothek'));
    await tester.pump(const Duration(milliseconds: 500));
    // Let the library future deliver to the new screen's FutureBuilder.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(LibraryScreen), findsOneWidget);
    expect(find.text('Workouts'), findsOneWidget);
  });

  testWidgets('Tagesvorschlag reagiert auf Erholung', (tester) async {
    final app = (await tester.runAsync(() async {
      final a = AppState();
      await a.library;
      return a;
    }))!;
    final history = ValueNotifier(
      TrainingHistory([
        CompletedRide(
          date: DateTime(2026, 12, 16, 18),
          workoutId: 'kk-sweetspot-3x12',
          category: WorkoutCategory.sweetspot,
          durationSec: 3840,
          tss: 69,
          level: 4,
          feeling: RideFeeling.moderate,
        ),
      ]),
    );
    await tester.binding.setSurfaceSize(const Size(1400, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: kellerkindTheme(),
        home: CoachScreen(
          app: app,
          history: history,
          storeFile: () async => null,
          stravaFactory: () async => null,
          clock: () => DateTime(2026, 12, 18, 17),
        ),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Ansehen und starten'), findsOneWidget);
    expect(find.text('Alternativen'), findsOneWidget);
    expect(find.text('Normal belastbar'), findsOneWidget);
    expect(find.textContaining('1 Einheiten in Kellerkind'), findsOneWidget);
    expect(
      find.text('Strava ist in diesem Build nicht eingerichtet.'),
      findsOneWidget,
    );

    await tester.tap(find.text('Erschöpft'));
    await tester.tap(find.text('Kaum geschlafen'));
    await tester.pump();
    expect(find.text('Ruhetag empfohlen'), findsOneWidget);
    expect(find.textContaining('Ruhetag'), findsWidgets);
  });

  test('beendete Fahrt wird zum Verlaufseintrag', () {
    final w = parseWorkoutFile({
      'formatVersion': 1,
      'source': {'name': 'T'},
      'workouts': [
        {
          'id': 'w',
          'name': 'W',
          'category': 'sweetspot',
          'tss': 40,
          'segments': [
            {'durationSec': 600, 'powerStart': 0.5, 'powerEnd': 0.5},
            {'durationSec': 1200, 'powerStart': 0.9, 'powerEnd': 0.9},
          ],
        },
      ],
    }).single;
    WorkoutPlayer player(int seconds) {
      final p = WorkoutPlayer(
        workout: w,
        ftp: 200,
        trainer: _Trainer(),
        readMetrics: () =>
            (power: 170, cadence: 90.0, heartRate: 140, speed: 30.0),
      )..start();
      for (var i = 0; i < seconds; i++) {
        p.advance(const Duration(seconds: 1));
      }
      p.finish();
      return p;
    }

    final full = player(1800);
    final ride = completedRideOf(full, feeling: RideFeeling.hard)!;
    expect(ride.workoutId, 'w');
    expect(ride.category, WorkoutCategory.sweetspot);
    expect(ride.level, isNotNull);
    expect(ride.feeling, RideFeeling.hard);
    expect(completedRideOf(full, rpe: 7)!.rpe, 7);
    expect(ride.tss, greaterThan(0));
    full.dispose();

    final half = player(900);
    expect(completedRideOf(half)!.level, isNull, reason: 'nur 50 % gefahren');
    half.dispose();

    final tiny = player(120);
    expect(completedRideOf(tiny), isNull);
    tiny.dispose();
  });
}
