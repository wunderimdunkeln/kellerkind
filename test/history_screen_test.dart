import 'package:flutter_test/flutter_test.dart';
import 'package:kellerkind/app_state.dart';
import 'package:kellerkind/coach/history.dart';
import 'package:kellerkind/theme/kellerkind_theme.dart';
import 'package:kellerkind/ui/history_screen.dart';
import 'package:kellerkind/workouts/workout.dart';
import 'package:material_ui/material_ui.dart';

CompletedRide _ride(DateTime d, {double tss = 60, RideFeeling? feeling}) =>
    CompletedRide(
      date: d,
      workoutId: 'kk-sweetspot-3x12',
      category: WorkoutCategory.sweetspot,
      durationSec: 3840,
      tss: tss,
      level: 4,
      feeling: feeling,
    );

void main() {
  final today = DateTime(2026, 12, 18, 17); // Freitag

  test('weeklyLoad summiert je Kalenderwoche ab Montag', () {
    final h = TrainingHistory([
      _ride(DateTime(2026, 12, 14, 7), tss: 50), // Mo dieser Woche
      _ride(DateTime(2026, 12, 18, 6), tss: 40),
      _ride(DateTime(2026, 12, 13, 20), tss: 70), // So der Vorwoche
    ]);
    final weeks = weeklyLoad(h, today, weeks: 3);
    expect(weeks.map((w) => w.monday), [
      DateTime(2026, 11, 30),
      DateTime(2026, 12, 7),
      DateTime(2026, 12, 14),
    ]);
    expect(weeks.map((w) => w.tss), [0, 70, 90]);
    expect(weeks.last.count, 2);
    expect(weeks.last.durationSec, 2 * 3840);
  });

  test('groupByMonth und Formatierung', () {
    final rides = [
      _ride(DateTime(2026, 12, 16, 18, 5)),
      _ride(DateTime(2026, 12, 2)),
      _ride(DateTime(2026, 11, 28)),
    ];
    final g = groupByMonth(rides);
    expect(g.map((m) => m.title), ['Dezember 2026', 'November 2026']);
    expect(g.first.rides.length, 2);
    expect(formatRideDate(DateTime(2026, 12, 16, 18, 5)), 'Mi 16.12. · 18:05');
    expect(formatRideDuration(2700), '45 min');
    expect(formatRideDuration(3840), '1:04 h');
  });

  testWidgets('zeigt Kennzahlen und gefahrene Trainings', (tester) async {
    final app = (await tester.runAsync(() async {
      final a = AppState();
      await a.library;
      return a;
    }))!;
    app.history.value = TrainingHistory([
      _ride(DateTime(2026, 12, 16, 18), feeling: RideFeeling.hard),
      _ride(DateTime(2026, 11, 20, 18)),
    ]);
    await tester.binding.setSurfaceSize(const Size(1200, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: kellerkindTheme(),
        home: HistoryScreen(app: app, clock: () => today),
      ),
    );
    await tester.pump();
    expect(find.text('FITNESS'), findsOneWidget);
    expect(find.text('DEZEMBER 2026'), findsOneWidget);
    expect(find.text('NOVEMBER 2026'), findsOneWidget);
    expect(find.text('Hart'), findsOneWidget);
    expect(find.text('Mi 16.12. · 18:00'), findsOneWidget);
    final name = app.library.then((l) => l.byId('kk-sweetspot-3x12')!.name);
    final text = (await tester.runAsync(() => name))!;
    await tester.pump();
    expect(find.text(text), findsNWidgets(2));
  });

  testWidgets('leerer Verlauf zeigt Hinweis', (tester) async {
    final app = AppState();
    await tester.pumpWidget(
      MaterialApp(
        theme: kellerkindTheme(),
        home: HistoryScreen(app: app, clock: () => today),
      ),
    );
    await tester.pump();
    expect(find.textContaining('Noch keine Trainings'), findsOneWidget);
  });
}
