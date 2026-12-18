import 'package:flutter_test/flutter_test.dart';
import 'package:kellerkind/theme/kellerkind_theme.dart';
import 'package:kellerkind/ui/design_preview.dart';
import 'package:kellerkind/ui/training/training_hud.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('power zones follow % of FTP', () {
    expect(PowerZone.of(0.40), PowerZone.z1);
    expect(PowerZone.of(0.56), PowerZone.z2);
    expect(PowerZone.of(0.95), PowerZone.z4);
    expect(PowerZone.of(1.05), PowerZone.z4);
    expect(PowerZone.of(1.30), PowerZone.z6);
    expect(PowerZone.of(2.00), PowerZone.z7);
  });

  test('clock format', () {
    expect(formatClock(const Duration(seconds: 5)), '0:05');
    expect(formatClock(const Duration(minutes: 3, seconds: 18)), '3:18');
    expect(
      formatClock(const Duration(hours: 1, minutes: 2, seconds: 3)),
      '1:02:03',
    );
  });

  test('theme has no rounded corners', () {
    final t = kellerkindTheme();
    expect(t.cardTheme.shape, isA<RoundedRectangleBorder>());
    expect(
      (t.cardTheme.shape! as RoundedRectangleBorder).borderRadius,
      BorderRadius.zero,
    );
    expect(t.colorScheme.brightness, Brightness.light);
  });

  for (final size in const [Size(1280, 720), Size(1920, 1080)]) {
    testWidgets('HUD lays out without overflow at $size', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: kellerkindTheme(),
          home: const TrainingHud(data: sampleHudData),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('3:18'), findsOneWidget);
      expect(find.text('241'), findsOneWidget);
      expect(find.textContaining('Halbzeit'), findsOneWidget);

      // The centre of the screen stays free for the video.
      final centre = Rect.fromCenter(
        center: Offset(size.width / 2, size.height / 2),
        width: size.width * 0.4,
        height: size.height * 0.3,
      );
      for (final e in find.byType(HudPanel).evaluate()) {
        final box = e.renderObject! as RenderBox;
        final r = box.localToGlobal(Offset.zero) & box.size;
        expect(r.overlaps(centre), isFalse, reason: 'panel at $r');
      }
    });
  }

  testWidgets('design preview opens', (tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(theme: kellerkindTheme(), home: const DesignPreviewScreen()),
    );
    await tester.tap(find.text('Komponenten'));
    await tester.pumpAndSettle();
    expect(find.text('Training starten'), findsOneWidget);
  });

  testWidgets('selected chips and segments stay readable', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: kellerkindTheme(),
        home: Scaffold(
          body: Column(
            children: [
              ChoiceChip(
                label: const Text('an'),
                selected: true,
                onSelected: (_) {},
              ),
              ChoiceChip(
                label: const Text('aus'),
                selected: false,
                onSelected: (_) {},
              ),
              SegmentedButton<int>(
                segments: const [
                  ButtonSegment(value: 1, label: Text('eins')),
                  ButtonSegment(value: 2, label: Text('zwei')),
                ],
                selected: const {1},
                onSelectionChanged: (_) {},
              ),
            ],
          ),
        ),
      ),
    );
    Color? colorOf(String text) => tester
        .widget<RichText>(
          find
              .descendant(of: find.text(text), matching: find.byType(RichText))
              .first,
        )
        .text
        .style
        ?.color;
    expect(colorOf('an'), KkColors.surface);
    expect(colorOf('aus'), KkColors.ink);
    expect(colorOf('eins'), KkColors.surface);
    expect(colorOf('zwei'), KkColors.ink);
  });
}
