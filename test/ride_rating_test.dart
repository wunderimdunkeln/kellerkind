import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kellerkind/account/rider_profile.dart';
import 'package:kellerkind/app_state.dart';
import 'package:kellerkind/builder/custom_workouts.dart';
import 'package:kellerkind/coach/coach.dart';
import 'package:kellerkind/coach/generator.dart';
import 'package:kellerkind/coach/goals.dart';
import 'package:kellerkind/coach/history.dart';
import 'package:kellerkind/player/trainer_target.dart';
import 'package:kellerkind/player/workout_player.dart';
import 'package:kellerkind/theme/kellerkind_theme.dart';
import 'package:kellerkind/ui/coach/coach_screen.dart';
import 'package:kellerkind/ui/coach/ride_feedback.dart';
import 'package:kellerkind/ui/library_screen.dart';
import 'package:kellerkind/workouts/workout.dart';
import 'package:material_ui/material_ui.dart';

/// Ordner für Bildschirmfotos (--dart-define=SHOTS=…), sonst keine.
const _shots = String.fromEnvironment('SHOTS');

class _Trainer implements TrainerTarget {
  @override
  bool trainerReady = true;
  @override
  Future<void> setTargetPower(int watts) async {}
  @override
  Future<void> setFreeRide() async {}
}

WorkoutPlayer _ridden(Workout w, double fraction) {
  final p = WorkoutPlayer(
    workout: w,
    ftp: 200,
    trainer: _Trainer(),
    readMetrics: () => (power: 150, cadence: 90.0, heartRate: 140, speed: 30.0),
  )..start();
  for (var i = 0; i < w.durationSec * fraction; i++) {
    p.advance(const Duration(seconds: 1));
  }
  p.finish();
  return p;
}

final _now = DateTime(2026, 12, 22, 17);

Future<(AppState, Workout)> _setUp(WidgetTester tester) async {
  final app = AppState();
  final lib = (await tester.runAsync(() => app.library))!;
  final plan = Coach(lib.workouts).suggest(
    SessionRequest(
      availableMinutes: 45,
      recovery: RecoveryState.normal,
      goal: TrainingGoal.ftp,
      date: _now,
    ),
    TrainingHistory(const []),
  );
  final gen = [
    plan.primary,
    ...plan.alternatives,
  ].singleWhere((s) => s.generated).workout;
  await tester.binding.setSurfaceSize(const Size(1400, 1000));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  if (_shots.isNotEmpty) await tester.runAsync(_fonts);
  return (app, gen);
}

Future<void> _fonts() async {
  final inter = FontLoader('Inter');
  for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
    inter.addFont(rootBundle.load('assets/fonts/Inter-$w.otf'));
  }
  await inter.load();
  final icons = File(
    '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/'
    'material_fonts/MaterialIcons-Regular.otf',
  );
  await (FontLoader('MaterialIcons')
        ..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync()))))
      .load();
}

Future<void> _shot(WidgetTester tester, String name) async {
  if (_shots.isEmpty) return;
  await tester.pumpAndSettle();
  await tester.runAsync(() async {
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byType(RepaintBoundary).first,
    );
    final image = await boundary.toImage(pixelRatio: 2);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$_shots/$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(png!.buffer.asUint8List());
  });
}

Widget _host(Widget home) => RepaintBoundary(
  child: MaterialApp(
    theme: kellerkindTheme(),
    debugShowCheckedModeBanner: false,
    home: home,
  ),
);

Widget _feedback(AppState app, WorkoutPlayer p) => _host(
  Scaffold(
    body: ListView(
      padding: const EdgeInsets.all(24),
      children: [
        RideFeedback.workout(app: app, player: p),
        const SizedBox(height: 3000),
      ],
    ),
  ),
);

void main() {
  testWidgets('abgeschlossenes generiertes Workout: bewertet, gespeichert', (
    tester,
  ) async {
    final (app, gen) = await _setUp(tester);
    final p = _ridden(gen, 1);
    await tester.pumpWidget(_feedback(app, p));
    await tester.pumpAndSettle();

    final kept = app.customWorkouts.generated.single;
    expect(kept.id, gen.id);
    expect(kept.name, gen.name);
    expect(kept.tss, gen.tss);
    expect(kept.durationSec, gen.durationSec);
    expect(kept.cues.map((c) => (c.atSec, c.text)), [
      for (final c in gen.cues) (c.atSec, c.text),
    ]);
    expect(find.textContaining('jetzt in deiner Bibliothek'), findsOneWidget);

    CompletedRide ride() => app.history.value.rides.single;
    expect(ride().liked, isNull);
    await tester.tap(find.text('Gut'));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('rpe-6')));
    await tester.pump();
    expect(ride().liked, isTrue);
    expect(ride().rpe, 6);
    await _shot(tester, 'bewertung');

    // Weg- und zurückscrollen behält die Angaben.
    await tester.drag(find.byType(ListView), const Offset(0, -2500));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, 2500));
    await tester.pumpAndSettle();
    expect((ride().rpe, ride().liked), (6, true));

    await tester.tap(find.text('Schlecht'));
    await tester.pump();
    expect(ride().liked, isFalse);
    await tester.tap(find.text('Schlecht'));
    await tester.pump();
    expect((ride().rpe, ride().liked), (6, null), reason: 'zurückgenommen');
    await tester.tap(find.text('Gut'));
    await tester.pump();

    // Die Bibliothek zeigt es mit Quelle und Bewertung.
    await tester.pumpWidget(_host(LibraryScreen(app: app)));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Generiert'));
    await tester.pumpAndSettle();
    expect(find.text('1 Workouts'), findsOneWidget);
    expect(find.byTooltip('Gut bewertet'), findsOneWidget);
    await _shot(tester, 'bibliothek');
    // Mit dem letzten verschwindet der Filter.
    await app.customWorkouts.delete(gen.id);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ChoiceChip, 'Generiert'), findsNothing);
    expect(find.text('0 Workouts'), findsNothing);
    p.dispose();
  });

  testWidgets('abgebrochen oder aus der Bibliothek: nicht gespeichert', (
    tester,
  ) async {
    final (app, gen) = await _setUp(tester);
    final half = _ridden(gen, 0.5);
    await tester.pumpWidget(_feedback(app, half));
    await tester.pumpAndSettle();
    expect(find.text('Wie fandest du das Workout?'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());

    final lib = (await tester.runAsync(() => app.library))!;
    final full = _ridden(lib.workouts.first, 1);
    await tester.pumpWidget(_feedback(app, full));
    await tester.pumpAndSettle();
    expect(app.history.value.rides, hasLength(2));
    expect(app.customWorkouts.workouts, isEmpty);
    half.dispose();
    full.dispose();
  });

  testWidgets('Startseite zeigt das generierte Workout', (tester) async {
    final (app, _) = await _setUp(tester);
    await tester.pumpWidget(
      _host(
        CoachScreen(
          app: app,
          isHome: true,
          storeFile: () async => null,
          stravaFactory: () async => null,
          clock: () => _now,
        ),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Neu generiert'), findsOneWidget);
    await _shot(tester, 'vorschlag');
  });

  test('gespeichertes übersteht Neustart und bleibt nach Bearbeiten', () async {
    final dir = await Directory.systemTemp.createTemp('kk');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/custom_workouts.json');
    final w = Coach(const []).generator.build(WorkoutCategory.sweetspot, 60, 4);
    final a = CustomWorkouts(file: file);
    await a.keepGenerated(w);
    await a.save(a.draftOf(w.id)!.copyWith(name: 'Umbenannt'));
    await a.keepGenerated(w);

    final b = CustomWorkouts(file: file);
    await b.load();
    expect(b.workouts.single.name, 'Umbenannt');
    expect(isGenerated(b.workouts.single), isTrue);
    expect(b.selfBuilt, isEmpty);
  });

  test('Abgleich behält die Kopie mit Bewertung', () {
    final bare = CompletedRide(
      date: DateTime.utc(2026, 12, 20),
      workoutId: 'a',
      category: WorkoutCategory.tempo,
      durationSec: 3600,
      tss: 50,
    );
    final a = TrainingHistory([bare.rated(true)]);
    final b = TrainingHistory([bare]);
    expect(mergeHistories(a, b).rides.single.liked, isTrue);
    expect(mergeHistories(b, a).rides.single.liked, isTrue);
  });
}
