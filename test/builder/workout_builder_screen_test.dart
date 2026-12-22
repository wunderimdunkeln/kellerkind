// Bilder zum Ansehen: --dart-define=SHOTS=/pfad
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kellerkind/app_state.dart';
import 'package:kellerkind/theme/kellerkind_theme.dart';
import 'package:kellerkind/ui/library_screen.dart';
import 'package:kellerkind/workouts/workout.dart';
import 'package:material_ui/material_ui.dart';

const _shots = String.fromEnvironment('SHOTS');
final _root = GlobalKey();

Future<void> _fonts() async {
  final inter = FontLoader('Inter');
  for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
    inter.addFont(rootBundle.load('assets/fonts/Inter-$w.otf'));
  }
  await inter.load();
  final icons = File(
    '${Platform.environment['FLUTTER_ROOT']}'
    '/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
  );
  final l = FontLoader('MaterialIcons')
    ..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())));
  await l.load();
}

Future<void> _shot(WidgetTester tester, String name) async {
  if (_shots.isEmpty) return;
  await tester.runAsync(() async {
    final b =
        _root.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await b.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$_shots/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

Future<AppState> _openLibrary(
  WidgetTester tester, {
  Size size = const Size(1280, 900),
}) async {
  // Außerhalb von runAsync, sonst wartet das Speichern auf die echte Uhr.
  final app = AppState();
  await tester.runAsync(() async {
    if (_shots.isNotEmpty) await _fonts();
    await app.library;
  });
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    RepaintBoundary(
      key: _root,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: kellerkindTheme(),
        home: LibraryScreen(app: app),
      ),
    ),
  );
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 100)),
  );
  await tester.pumpAndSettle();
  return app;
}

Finder _field(String label) => find.byWidgetPredicate(
  (w) => w is TextField && w.decoration?.labelText == label,
);

void main() {
  testWidgets('bauen, speichern, bearbeiten, kopieren, löschen', (
    tester,
  ) async {
    final app = await _openLibrary(tester);
    await tester.tap(find.text('Workout bauen'));
    await tester.pumpAndSettle();

    // Neue Serie landet zwischen Auf- und Abwärmen.
    await tester.tap(find.text('Intervallserie'));
    await tester.pumpAndSettle();
    await tester.enterText(_field('Dauer'), '12');
    await tester.pump();
    await tester.enterText(_field('Leistung'), '95');
    await tester.pump();
    await tester.enterText(_field('Trittfrequenz'), '90');
    await tester.pump();
    await tester.tap(find.text('Hinweis hinzufügen'));
    await tester.pumpAndSettle();
    await tester.enterText(_field('Text während der Fahrt'), 'Ruhig bleiben');
    await tester.pumpAndSettle();
    await _shot(tester, 'builder');

    // Ohne Namen wird nicht gespeichert.
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    expect(find.text('Gib deinem Workout einen Namen.'), findsOneWidget);
    expect(app.customWorkouts.workouts, isEmpty);

    await tester.enterText(_field('Name'), 'Mein Schwellentraining');
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();

    var w = app.customWorkouts.workouts.single;
    expect(w.segments, hasLength(8));
    expect(w.segments[1].durationSec, 720);
    expect(w.segments[1].powerStart, 0.95);
    expect(w.segments[1].cadence, 90);
    expect(w.category, WorkoutCategory.threshold);
    expect(w.cues, hasLength(3));
    // Danach steht die Detailseite offen, bereit zum Fahren.
    expect(find.textContaining('Workout starten'), findsOneWidget);
    await _shot(tester, 'detail');

    // Bearbeiten: gleiche Kennung, Detailseite zeigt den neuen Stand.
    await tester.tap(find.text('Bearbeiten'));
    await tester.pumpAndSettle();
    await tester.enterText(_field('Wiederholungen'), '4');
    await tester.pump();
    await tester.enterText(_field('Name'), 'Schwelle lang');
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    expect(app.customWorkouts.workouts.single.id, w.id);
    expect(app.customWorkouts.workouts.single.segments, hasLength(10));
    expect(find.text('Schwelle lang'), findsWidgets);

    // Kopieren behält die Serie und lässt das Original stehen.
    await tester.tap(find.text('Kopieren'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    expect(app.customWorkouts.workouts, hasLength(2));
    w = app.customWorkouts.workouts.first;
    expect(w.name, 'Schwelle lang (Kopie)');
    expect(app.customWorkouts.draftOf(w.id)!.blocks[1].repeat, 4);

    // Löschen führt zurück zur Bibliothek.
    await tester.tap(find.byTooltip('Workout löschen'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Löschen'));
    await tester.pumpAndSettle();
    expect(app.customWorkouts.workouts.single.name, 'Schwelle lang');
    expect(find.widgetWithText(ChoiceChip, 'Selbst gebaut'), findsOneWidget);
    final first = tester.widget<ListTile>(find.byType(ListTile).first);
    expect((first.title! as Text).data, 'Schwelle lang');
    await _shot(tester, 'library');
  });

  testWidgets('Vorlage aus der Bibliothek, Verwerfen fragt nach', (
    tester,
  ) async {
    final app = await _openLibrary(tester);
    await tester.enterText(find.byType(TextField).first, 'Rampentest');
    await tester.pumpAndSettle();
    await tester.tap(find.byType(ListTile).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kopie bearbeiten'));
    await tester.pumpAndSettle();
    await _shot(tester, 'template');

    await tester.enterText(_field('Name'), 'Anders');
    await tester.pump();
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('Änderungen verwerfen?'), findsOneWidget);
    await tester.tap(find.text('Weiter bearbeiten'));
    await tester.pumpAndSettle();
    expect(find.text('Anders'), findsOneWidget);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Verwerfen'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Workout starten'), findsOneWidget);
    expect(app.customWorkouts.workouts, isEmpty);
  });

  testWidgets('Löschen rückgängig, Grenzen, Rampe, Klick ins Profil', (
    tester,
  ) async {
    await _openLibrary(tester);
    await tester.tap(find.text('Workout bauen'));
    await tester.pumpAndSettle();
    String facts() =>
        tester.widget<Text>(find.byKey(const Key('builder-facts'))).data!;
    expect(facts(), startsWith('18:00'));

    await tester.tap(find.byTooltip('Löschen').first);
    await tester.pumpAndSettle();
    expect(facts(), startsWith('8:00'));
    await tester.tap(find.text('Rückgängig'));
    await tester.pumpAndSettle();
    expect(facts(), startsWith('18:00'));

    // Klick rechts ins Profil öffnet das Ausfahren (Rampe 60 → 40 %).
    final chart = tester.getRect(find.byKey(const Key('builder-chart')));
    await tester.tapAt(Offset(chart.right - 20, chart.center.dy));
    await tester.pumpAndSettle();
    expect(_field('Leistung bis'), findsOneWidget);

    // 999 % geht nicht: beim Verlassen gilt die Obergrenze.
    await tester.enterText(_field('Leistung von'), '999');
    await tester.tap(_field('Name'));
    await tester.pumpAndSettle();
    expect(find.textContaining('300 → 40 %'), findsOneWidget);

    await tester.tap(find.widgetWithText(ChoiceChip, 'Rampe'));
    await tester.pumpAndSettle();
    expect(_field('Leistung bis'), findsNothing);
    expect(find.textContaining('300 % (600 W)'), findsOneWidget);
    await tester.tap(find.byTooltip('Leistung verringern'));
    await tester.pumpAndSettle();
    expect(find.textContaining('299 % (598 W)'), findsOneWidget);
  });

  testWidgets('Schritte per Griff verschieben', (tester) async {
    await _openLibrary(tester);
    await tester.tap(find.text('Workout bauen'));
    await tester.pumpAndSettle();
    final handles = find.byIcon(Icons.drag_indicator);
    final g = await tester.startGesture(tester.getCenter(handles.first));
    await tester.pump(const Duration(milliseconds: 100));
    for (var i = 0; i < 8; i++) {
      await g.moveBy(const Offset(0, 10));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await g.up();
    await tester.pumpAndSettle();
    final cooldown = tester.getTopLeft(find.textContaining('8:00 Ausfahren'));
    final warmup = tester.getTopLeft(find.textContaining('10:00 Aufwärmen'));
    expect(cooldown.dy, lessThan(warmup.dy));
  });

  testWidgets('passt in ein schmales Fenster', (tester) async {
    await _openLibrary(tester, size: const Size(800, 600));
    await tester.tap(find.text('Workout bauen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Intervallserie'));
    await tester.pumpAndSettle();
    await _shot(tester, 'narrow');
    expect(tester.takeException(), isNull);
  });

  testWidgets('Vorschlag erstellen, übernehmen, rückgängig, speichern', (
    tester,
  ) async {
    final app = await _openLibrary(tester);
    await tester.tap(find.text('Workout bauen'));
    await tester.pumpAndSettle();
    Future<void> propose() async {
      await tester.tap(find.text('Vorschlag erstellen'));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();
    }

    await propose();
    await tester.tap(find.widgetWithText(ChoiceChip, 'VO2max'));
    await tester.tap(find.widgetWithText(ChoiceChip, '75 min'));
    await tester.tap(find.widgetWithText(ChoiceChip, 'Fordernd'));
    await tester.pumpAndSettle();
    await _shot(tester, 'proposals');
    expect(find.textContaining('1:15:00'), findsWidgets);
    await tester.tap(find.text('Übernehmen').first);
    await tester.pumpAndSettle();
    await _shot(tester, 'proposal-in-builder');
    String facts() =>
        tester.widget<Text>(find.byKey(const Key('builder-facts'))).data!;
    expect(facts(), allOf(startsWith('1:15:00'), endsWith('VO2max')));

    await tester.tap(find.text('Rückgängig'));
    await tester.pumpAndSettle();
    expect(facts(), startsWith('18:00'));

    await propose();
    await tester.tap(find.text('Übernehmen').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    final w = app.customWorkouts.workouts.single;
    expect(w.durationSec, 3600);
    expect(w.category, WorkoutCategory.sweetspot);
    expect(w.cues, isNotEmpty);
    expect(w.id, startsWith('custom-'));
  });
}
