import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kellerkind/app_state.dart';
import 'package:kellerkind/overlay/overlay_window.dart';
import 'package:kellerkind/ui/ride_screen.dart';
import 'package:kellerkind/ui/training/compact_hud.dart';
import 'package:kellerkind/overlay/click_region.dart';
import 'package:kellerkind/settings/app_settings.dart';
import 'package:kellerkind/ui/training/hud_layout.dart';
import 'package:kellerkind/ui/training/training_hud.dart';
import 'package:kellerkind/workouts/workout.dart';
import 'package:material_ui/material_ui.dart';

class FakeWindow implements OverlayWindow {
  final List<String> log = [];
  List<Rect>? region;
  @override
  bool get supported => true;
  @override
  Future<void> enter({required bool transparent}) async =>
      log.add('enter transparent=$transparent');
  @override
  Future<void> setTransparent(bool transparent) async =>
      log.add('transparent $transparent');
  @override
  Future<void> setClickRegion(List<Rect>? rects) async {
    region = rects;
    log.add(rects == null ? 'region all' : 'region ${rects.length}');
  }

  @override
  Future<void> enterCompact(Size size, double opacity) async =>
      log.add('compact ${size.width.round()}x${size.height.round()} $opacity');
  @override
  Future<void> setOpacity(double opacity) async => log.add('opacity $opacity');
  @override
  void startDragging() => log.add('drag');
  @override
  Future<void> exit() async => log.add('exit');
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
    test(
      'enter, transparency, click region and exit reach the window',
      () async {
        final w = FakeWindow();
        final c = OverlayController(w);
        await c.enter();
        expect(c.active, isTrue);
        expect(c.seeThrough, isTrue);
        await c.updateTiles([const Rect.fromLTWH(0, 0, 10, 10)]);
        // Same tiles again: nothing new for the window.
        await c.updateTiles([const Rect.fromLTWH(0, 0, 10, 10)]);
        await c.setTransparent(false);
        // Opaque: the whole window takes clicks, tiles don't matter.
        await c.updateTiles([const Rect.fromLTWH(5, 5, 10, 10)]);
        await c.exit();
        expect(c.active, isFalse);
        expect(w.log, [
          'enter transparent=true',
          'region all',
          'region 1',
          'transparent false',
          'exit',
        ]);
      },
    );

    test('switching transparency back on restores the click region', () async {
      final w = FakeWindow();
      final c = OverlayController(w, transparent: ValueNotifier(false));
      await c.enter();
      await c.updateTiles([const Rect.fromLTWH(0, 0, 10, 10)]);
      expect(w.region, isNull);
      await c.setTransparent(true);
      expect(w.region, hasLength(1));
    });

    test('a dialog gets the whole window, then the tiles again', () async {
      final w = FakeWindow();
      final c = OverlayController(w);
      await c.enter();
      await c.updateTiles([const Rect.fromLTWH(0, 0, 10, 10)]);
      await c.whileCapturingAll(() async {
        expect(w.region, isNull);
      });
      expect(w.region, hasLength(1));
    });

    test('small window: opacity, switching variants, exit', () async {
      final w = FakeWindow();
      final c = OverlayController(w);
      await c.enterCompact();
      expect(c.compact, isTrue);
      expect(c.seeThrough, isFalse);
      // No click region for the small window.
      await c.updateTiles([const Rect.fromLTWH(0, 0, 10, 10)]);
      await c.adjustOpacity(10);
      for (var i = 0; i < 30; i++) {
        await c.adjustOpacity(-5);
      }
      expect(c.opacity, 0.3);
      await c.toggle(); // O: over to the full-screen variant
      expect(c.mode, OverlayMode.screen);
      expect(c.seeThrough, isTrue);
      await c.exit();
      expect(w.log.first, 'compact 480x270 0.85');
      expect(w.log[1], 'opacity 0.95');
      expect(w.log, containsAllInOrder(['enter transparent=true', 'exit']));
      expect(w.log.where((e) => e.startsWith('region')), hasLength(1));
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

  group('click region', () {
    test('overlapping tiles become disjoint rectangles of the same area', () {
      final cover = disjointCover(const [
        Rect.fromLTWH(0, 0, 100, 50),
        Rect.fromLTWH(50, 25, 100, 50),
        Rect.fromLTWH(300, 300, 10, 10),
      ]);
      double area(Rect r) => r.width * r.height;
      expect(cover.fold(0.0, (a, r) => a + area(r)), 5000 + 5000 - 1250 + 100);
      for (var i = 0; i < cover.length; i++) {
        for (var j = i + 1; j < cover.length; j++) {
          final o = cover[i].intersect(cover[j]);
          expect(o.width <= 0 || o.height <= 0, isTrue);
        }
      }
    });

    test('polygon starts and ends at the window corner', () {
      final p = regionPolygon(const [Rect.fromLTWH(10, 10, 20, 20)]);
      expect(p.first, Offset.zero);
      expect(p.last, Offset.zero);
      expect(p, contains(const Offset(30, 30)));
      expect(regionPolygon(const []), [Offset.zero]);
    });
  });

  group('HudLayout', () {
    test('moving, scale and opacity survive a save and reload', () {
      final a = HudLayout()
        ..area = const Size(1000, 500)
        ..rects[HudTile.power] = const Rect.fromLTWH(10, 400, 200, 100);
      a.moveBy(HudTile.power, const Offset(90, -200));
      expect(a.positionOf(HudTile.power), const Offset(0.1, 0.4));
      a.scale = 1.33;
      expect(a.scale, 1.35);
      a.adjustOpacity(-50);
      expect(a.opacity, 0.42);
      final b = HudLayout()..applyJson(a.toJson());
      expect(b.positionOf(HudTile.power), const Offset(0.1, 0.4));
      expect(b.scale, 1.35);
      expect(b.opacity, 0.42);
      b.reset();
      expect(b.isDefault, isTrue);
      expect(b.positionOf(HudTile.power), isNull);
    });

    test('each style keeps its own positions; old files still load', () {
      final l = HudLayout()
        ..area = const Size(1000, 500)
        ..rects[HudTile.power] = const Rect.fromLTWH(0, 0, 100, 50);
      l.moveBy(HudTile.power, const Offset(100, 50));
      l.style = HudStyle.minimal;
      expect(l.positionOf(HudTile.power), isNull);
      final b = HudLayout()..applyJson(l.toJson());
      expect(b.style, HudStyle.minimal);
      b.style = HudStyle.tiles;
      expect(b.positionOf(HudTile.power), const Offset(0.1, 0.1));
      // Settings from before the minimal style: no 'style' key.
      final old = HudLayout()
        ..applyJson({
          'tiles': {
            'cue': [0.5, 0.5],
          },
        });
      expect(old.style, HudStyle.tiles);
      expect(old.positionOf(HudTile.cue), const Offset(0.5, 0.5));
    });

    test('tiles stay inside the area and limits hold', () {
      final l = HudLayout()
        ..area = const Size(1000, 500)
        ..rects[HudTile.cue] = const Rect.fromLTWH(10, 10, 200, 100);
      l.moveBy(HudTile.cue, const Offset(5000, -5000));
      expect(l.rects[HudTile.cue]!.topLeft, const Offset(800, 0));
      l.scale = 9;
      expect(l.scale, HudLayout.maxScale);
      l.adjustOpacity(-100);
      expect(l.opacity, HudLayout.minOpacity);
    });

    test('settings save the layout only when a drag ends', () {
      final s = AppSettings();
      final l = s.hud
        ..area = const Size(1000, 500)
        ..rects[HudTile.total] = const Rect.fromLTWH(10, 10, 200, 100);
      final before = l.saveRequests.value;
      l.moveBy(HudTile.total, const Offset(1, 1));
      l.moveBy(HudTile.total, const Offset(1, 1));
      expect(l.saveRequests.value, before);
      l.commit();
      expect(l.saveRequests.value, before + 1);
      expect(s.toJson()['hud']['tiles'], contains('total'));
    });
  });

  testWidgets('ride screen: overlay mode, transparency and moving tiles', (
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

    // The control bar is hidden while riding; the mouse at the top edge
    // brings it up, and it stays while the mouse is there.
    bool barShown() => !tester
        .widget<IgnorePointer>(
          find
              .ancestor(
                of: find.byTooltip('Workout beenden'),
                matching: find.byType(IgnorePointer),
              )
              .first,
        )
        .ignoring;
    expect(barShown(), isFalse);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: const Offset(640, 400));
    await tester.pump();
    expect(barShown(), isFalse);
    await mouse.moveTo(const Offset(640, 2));
    await tester.pump();
    expect(barShown(), isTrue);

    await tester.tap(
      find.byTooltip('Overlay-Modus: Anzeigen über deinem Video (O)'),
    );
    await tester.pump();
    await tester.pump();
    expect(app.overlay.active, isTrue);
    expect(find.text('225'), findsOneWidget); // 90 % of 250 W
    expect(find.text('Locker treten'), findsOneWidget);
    // Clicks only land on the tiles.
    expect(window.log.first, 'enter transparent=true');
    expect(window.region, isNotNull);
    // The top strip that brings the bar up is part of the click region.
    expect(window.region, contains(const Rect.fromLTWH(0, 0, 1280, 6)));
    expect(window.region!.length, greaterThanOrEqualTo(7));
    expect(
      tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
      Colors.transparent,
    );

    // Drag the power tile up; it moves and the click region follows.
    final layout = app.settings.hud;
    final before = layout.rects[HudTile.power]!;
    await tester.drag(find.text('LEISTUNG'), const Offset(0, -200));
    await tester.pump();
    await tester.pump();
    expect(layout.rects[HudTile.power]!.top, closeTo(before.top - 200, 1));
    expect(window.region, contains(layout.rects[HudTile.power]));
    expect(layout.positionOf(HudTile.power), isNotNull);

    // Bigger tiles.
    final small = layout.rects[HudTile.interval]!.size;
    layout.scale = 1.5;
    await tester.pump();
    expect(
      layout.rects[HudTile.interval]!.width,
      closeTo(small.width * 1.5, 1),
    );

    // Reset puts everything back.
    await tester.tap(
      find.byTooltip('Kacheln, Größe und Deckkraft zurücksetzen'),
    );
    await tester.pump();
    expect(layout.isDefault, isTrue);
    expect(layout.rects[HudTile.power]!.top, closeTo(before.top, 1));

    // Minimal style: numbers and a flat strip, the middle stays free.
    await tester.tap(
      find.byTooltip('Ansicht Minimal: nur Zahlen, Mitte frei (M)'),
    );
    await tester.pump();
    await tester.pump();
    expect(layout.style, HudStyle.minimal);
    expect(find.text('LEISTUNG'), findsNothing);
    final strip = layout.rects[HudTile.profile]!;
    expect(strip.height, lessThan(60));
    expect(strip.bottom, greaterThan(680));
    final middle = const Rect.fromLTWH(0, 0, 1280, 720).deflate(200);
    for (final MapEntry(:key, :value) in layout.rects.entries) {
      if (key == HudTile.controls) continue;
      expect(value.overlaps(middle), isFalse, reason: '$key');
    }
    expect(window.region, contains(strip));
    await tester.tap(find.byTooltip('Ansicht Kacheln (M)'));
    await tester.pump();
    expect(layout.style, HudStyle.tiles);

    // Background on: the app is opaque again.
    await tester.tap(
      find.byTooltip('Hintergrund anzeigen, Klicks bleiben in der App (T)'),
    );
    await tester.pump();
    expect(app.overlay.seeThrough, isFalse);
    expect(window.log, contains('transparent false'));
    expect(
      tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
      isNull,
    );

    await tester.tap(find.byTooltip('Großes Fenster (O)'));
    await tester.pump();
    expect(app.overlay.active, isFalse);
    expect(window.log.last, 'exit');

    // The small window with everything in one block.
    await tester.tap(
      find.byTooltip('Kleines Fenster: alles in einer Kachel (K)'),
    );
    await tester.pump();
    expect(app.overlay.compact, isTrue);
    expect(find.byType(CompactHud), findsOneWidget);
    expect(find.byType(TrainingHud), findsNothing);
    expect(window.log.last, 'compact 480x270 0.85');
    await tester.tap(find.byTooltip('Großes Fenster (K)'));
    await tester.pump();
    expect(app.overlay.active, isFalse);
    expect(find.byType(TrainingHud), findsOneWidget);

    // Mouse away: the bar hides after a moment.
    await mouse.moveTo(const Offset(640, 400));
    await tester.pump(const Duration(milliseconds: 500));
    expect(barShown(), isTrue);
    await tester.pump(const Duration(seconds: 2));
    expect(barShown(), isFalse);
    // A bar moved elsewhere also comes up when the mouse reaches its place.
    final bar = app.settings.hud.rects[HudTile.controls]!;
    await mouse.moveTo(bar.center);
    await tester.pump();
    expect(barShown(), isTrue);

    // Leave the ride cleanly so no timer outlives the test.
    app.overlay.exit();
    await tester.pumpWidget(const SizedBox());
  });
}
