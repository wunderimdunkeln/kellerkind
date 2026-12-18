import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kellerkind/app_state.dart';
import 'package:kellerkind/main.dart';

void main() {
  testWidgets('start page opens library, library opens a workout', (
    tester,
  ) async {
    final app = (await tester.runAsync(() async {
      final a = AppState();
      await a.library;
      return a;
    }))!;
    await tester.binding.setSurfaceSize(const Size(1400, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(KellerkindApp(app: app));
    // Let the already-loaded library future deliver to the FutureBuilder.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    // Startseite ist der Tagesvorschlag, die Bibliothek kommt per Button.
    expect(find.text('Trainingsvorschlag'), findsOneWidget);
    await tester.tap(find.text('Workoutbibliothek'));
    await tester.pump(const Duration(milliseconds: 500));
    // Let the library future deliver to the new screen's FutureBuilder.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Workouts'), findsOneWidget);
    expect(find.text('Rampentest'), findsOneWidget);

    await tester.tap(find.text('Rampentest'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.textContaining('Workout starten'), findsOneWidget);

    await tester.tap(find.textContaining('Workout starten'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Start'), findsOneWidget);
  });
}
