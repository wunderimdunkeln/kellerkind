import 'package:flutter_test/flutter_test.dart';
import 'package:kellerkind/app_state.dart';
import 'package:kellerkind/overlay/overlay_window.dart';
import 'package:kellerkind/ui/ride_screen.dart';
import 'package:kellerkind/ui/training/compact_hud.dart';
import 'package:kellerkind/ui/training/training_hud.dart';
import 'package:kellerkind/workouts/workout.dart';
import 'package:material_ui/material_ui.dart';

class FakeWindow implements OverlayWindow {
  final List<String> log = [];
  @override
  bool get supported => true;
  @override
  Future<void> enter(Size size, double opacity) async =>
      log.add('enter ${size.width.round()}x${size.height.round()} $opacity');
  @override
  Future<void> setOpacity(double opacity) async => log.add('opacity $opacity');
  @override
  Future<void> exit() async => log.add('exit');
  @override
  void startDragging() => log.add('drag');
}

Workout _workout() => parseWorkoutFile({
  'formatVersion': 1,
  'source': {'name': 'T'},
  'workouts': [
    {
      'id': 'w',
      'name': 'Testfahrt',
      'category': 'sweetspot',
      'segments': [
        {'durationSec': 60, 'powerStart': 0.9, 'powerEnd': 0.9},
      ],
      'cues': [
        {'atSec': 0, 'text': 'Locker treten', 'durationSec': 30},
      ],
    },
  ],
}).single;

void main() {
  group('OverlayController', () {
    test('enter, opacity and exit reach the window', () async {
      final w = FakeWindow();
      final c = OverlayController(w);
      await c.enter();
      expect(c.active, isTrue);
      await c.adjustOpacity(10);
      await c.exit();
      expect(c.active, isFalse);
      expect(w.log, ['enter 480x270 0.85', 'opacity 0.95', 'exit']);
    });

    test('opacity stays between 30 and 100 %', () async {
      final c = OverlayController(FakeWindow());
      for (var i = 0; i < 30; i++) {
        await c.adjustOpacity(-5);
      }
      expect(c.opacity, 0.3);
      for (var i = 0; i < 30; i++) {
        await c.adjustOpacity(5);
      }
      expect(c.opacity, 1.0);
    });

    test('does nothing where unsupported', () async {
      final c = OverlayController(NoopOverlayWindow());
      await c.enter();
      expect(c.active, isFalse);
    });

    test('exit twice only restores once', () async {
      final w = FakeWindow();
      final c = OverlayController(w);
      await c.enter();
      await c.exit();
      await c.exit();
      expect(w.log.where((e) => e == 'exit'), hasLength(1));
    });
  });

  testWidgets('ride screen switches to the compact overlay and back', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final window = FakeWindow();
    final app = AppState(overlayWindow: window);
    await tester.pumpWidget(
      MaterialApp(
        home: RideScreen(app: app, workout: _workout(), ftp: 250),
      ),
    );
    await tester.tap(find.text('Start'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(TrainingHud), findsOneWidget);

    await tester.tap(
      find.byTooltip('Overlay-Modus: kleines Fenster über deinem Video (O)'),
    );
    await tester.pump();
    expect(app.overlay.active, isTrue);
    expect(find.byType(CompactHud), findsOneWidget);
    expect(find.text('225'), findsOneWidget); // 90 % of 250 W
    expect(find.text('Locker treten'), findsOneWidget);

    await tester.tap(find.byTooltip('Großes Fenster (O)'));
    await tester.pump();
    expect(app.overlay.active, isFalse);
    expect(find.byType(TrainingHud), findsOneWidget);
    expect(window.log.first, startsWith('enter'));
    expect(window.log.last, 'exit');

    // Leave the ride cleanly so no timer outlives the test.
    app.overlay.exit();
    await tester.pumpWidget(const SizedBox());
  });
}
