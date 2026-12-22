import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kellerkind/theme/tokens.dart';
import 'package:kellerkind/ui/training/compact_hud.dart';
import 'package:kellerkind/ui/training/hud_data.dart';
import 'package:kellerkind/ui/training/hud_layout.dart';
import 'package:kellerkind/ui/training/training_hud.dart';
import 'package:kellerkind/ui/training/workout_profile.dart';
import 'package:material_ui/material_ui.dart';

const _w = 200;
const _h = 100;

/// Renders the profile at 200×100 and returns a pixel reader.
Future<Color Function(int x, int y)> _render(
  WidgetTester tester,
  WorkoutProfile profile,
) async {
  final key = GlobalKey();
  await tester.pumpWidget(
    Center(
      child: RepaintBoundary(
        key: key,
        child: SizedBox(
          width: _w.toDouble(),
          height: _h.toDouble(),
          child: profile,
        ),
      ),
    ),
  );
  late ByteData bytes;
  await tester.runAsync(() async {
    final box = key.currentContext!.findRenderObject()!;
    final image = await (box as RenderRepaintBoundary).toImage();
    bytes = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
  });
  return (x, y) {
    final o = (y * _w + x) * 4;
    return Color.fromARGB(
      bytes.getUint8(o + 3),
      bytes.getUint8(o),
      bytes.getUint8(o + 1),
      bytes.getUint8(o + 2),
    );
  };
}

/// The heart rate line, also where its edge is blended with the block below.
bool _isHeartRate(Color c) => c.r - c.g > 0.3 && c.b > c.g;

/// Whether the heart rate line shows up in the pixel columns [from]..[to].
bool _hasHeartRate(Color Function(int, int) at, int from, int to) {
  for (var x = from; x < to; x++) {
    for (var y = 0; y < _h; y++) {
      if (_isHeartRate(at(x, y))) return true;
    }
  }
  return false;
}

void main() {
  // One threshold block of 200 s: 1 px per second.
  const segments = [HudSegment(Duration(seconds: 200), 0.95)];

  testWidgets('ridden part is tinted, the rest in full colour', (tester) async {
    final at = await _render(
      tester,
      const WorkoutProfile(segments: segments, progress: 0.5),
    );
    expect(at(50, 90), PowerZone.z4.tint);
    expect(at(150, 90), PowerZone.z4.color);
  });

  testWidgets('a preview without progress is in full colour', (tester) async {
    final at = await _render(tester, const WorkoutProfile(segments: segments));
    expect(at(50, 90), PowerZone.z4.color);
    expect(at(150, 90), PowerZone.z4.color);
  });

  test('zone pieces cut a ramp at every boundary', () {
    final up = zonePieces(0.46, 0.96);
    expect(up.map((p) => p.zone), [
      PowerZone.z1,
      PowerZone.z2,
      PowerZone.z3,
      PowerZone.z4,
    ]);
    expect(up[1].from, closeTo(0.2, 1e-9));
    expect(up[1].to, closeTo(0.6, 1e-9));
    expect(up.first.from, 0);
    expect(up.last.to, 1);

    final down = zonePieces(0.96, 0.46);
    expect(down.map((p) => p.zone), up.reversed.map((p) => p.zone));
    expect(zonePieces(0.91, 0.91).single.zone, PowerZone.z4);
  });

  testWidgets('a ramp ahead changes colour at the zone boundary', (
    tester,
  ) async {
    // 0.46 to 0.66 of FTP: zone 2 starts halfway, at x = 100.
    final at = await _render(
      tester,
      const WorkoutProfile(
        segments: [HudSegment(Duration(seconds: 200), 0.46, 0.66)],
        progress: 0.25,
      ),
    );
    expect(at(25, 90), PowerZone.z1.tint);
    expect(at(95, 90), PowerZone.z1.color);
    expect(at(105, 90), PowerZone.z2.color);

    final ridden = await _render(
      tester,
      const WorkoutProfile(
        segments: [HudSegment(Duration(seconds: 200), 0.46, 0.66)],
        progress: 1,
      ),
    );
    expect(ridden(95, 90), PowerZone.z1.tint);
    expect(ridden(105, 90), PowerZone.z2.tint);
  });

  testWidgets('power line has the colour of the measured zone', (tester) async {
    final at = await _render(
      tester,
      WorkoutProfile(
        segments: segments,
        progress: 0.5,
        showFtpLine: false,
        ftp: 200,
        trace: [
          for (var t = 0; t < 90; t++) HudSample(t, power: t < 45 ? 120 : 200),
        ],
      ),
    );
    bool has(PowerZone z, int x) =>
        [for (var y = 0; y < _h; y++) at(x, y)].contains(z.color);
    expect(has(PowerZone.z2, 20), isTrue);
    expect(has(PowerZone.z4, 20), isFalse);
    expect(has(PowerZone.z4, 70), isTrue);
    expect(has(PowerZone.z2, 70), isFalse);
  });

  testWidgets('traces leave gaps for missing values and stay on the chart', (
    tester,
  ) async {
    final at = await _render(
      tester,
      WorkoutProfile(
        segments: segments,
        progress: 0.5,
        showFtpLine: false,
        ftp: 200,
        trace: [
          for (var t = 0; t < 90; t++)
            HudSample(
              t,
              // Far off the scale, clamped to the top edge.
              power: 2000,
              // Strap lost between 30 and 60 s.
              heartRate: t >= 30 && t < 60 ? null : 120,
            ),
        ],
      ),
    );
    // 120 bpm is the middle of 40..200.
    expect(_isHeartRate(at(15, 50)), isTrue);
    expect(_isHeartRate(at(75, 50)), isTrue);
    expect(_hasHeartRate(at, 32, 58), isFalse);
    expect(_hasHeartRate(at, 101, _w), isFalse);
    // 2000 W at FTP 200 is zone 7, drawn at the top inside its outline.
    expect(at(45, 2), PowerZone.z7.color);
  });

  testWidgets('all ride views pass the trace to the profile', (tester) async {
    const data = TrainingHudData(
      workoutName: 'Test',
      ftp: 200,
      segments: segments,
      elapsed: Duration(seconds: 2),
      intervalName: 'Intervall',
      intervalRemaining: Duration(seconds: 198),
      targetPower: 190,
      trace: [HudSample(0, power: 180), HudSample(1, power: 190)],
    );
    for (final view in [
      const CompactHud(data: data),
      const TrainingHud(data: data),
      TrainingHud(data: data, layout: HudLayout()..style = HudStyle.minimal),
    ]) {
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: view)));
      final profile = tester.widget<WorkoutProfile>(
        find.byType(WorkoutProfile),
      );
      expect(profile.trace, same(data.trace));
      expect(profile.ftp, 200);
    }
  });
}
