import 'package:flutter_test/flutter_test.dart';
import 'package:kellerkind/app_state.dart';
import 'package:kellerkind/theme/kellerkind_theme.dart';
import 'package:kellerkind/ui/library_screen.dart';
import 'package:kellerkind/workouts/workout_library.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('Bibliothek filtert nach Quelle und sortiert nach TSS', (
    tester,
  ) async {
    late WorkoutLibrary lib;
    final app = (await tester.runAsync(() async {
      final a = AppState();
      lib = await a.library;
      return a;
    }))!;
    await tester.binding.setSurfaceSize(const Size(1400, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(theme: kellerkindTheme(), home: LibraryScreen(app: app)),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('${lib.workouts.length} Workouts'), findsOneWidget);

    // Nur eigene Workouts.
    await tester.tap(find.widgetWithText(ChoiceChip, 'Eigene'));
    await tester.pump();
    final own = lib.filter(source: 'Kellerkind');
    expect(find.text('${own.length} Workouts'), findsOneWidget);

    // Nach TSS absteigend: das härteste eigene Workout steht oben.
    await tester.tap(find.byKey(const Key('library-sort')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('TSS').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('library-sort-direction')));
    await tester.pump();
    final hardest =
        sortWorkouts(own, WorkoutSort.tss, ascending: false).first;
    final firstTile = tester.widget<ListTile>(find.byType(ListTile).first);
    expect((firstTile.title! as Text).data, hardest.name);
  });
}
