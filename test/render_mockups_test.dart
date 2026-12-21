// Renders the design mockups in docs/design/mockups/ as PNG files.
//
//   flutter test test/render_mockups_test.dart --dart-define=MOCKUPS=true
//
// Skipped in normal test runs.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kellerkind/theme/kellerkind_theme.dart';
import 'package:kellerkind/ui/design_preview.dart';
import 'package:kellerkind/ui/training/compact_hud.dart';
import 'package:kellerkind/ui/training/hud_data.dart';
import 'package:kellerkind/ui/training/hud_layout.dart';
import 'package:kellerkind/ui/training/training_hud.dart';
import 'package:material_ui/material_ui.dart';

const _enabled = bool.fromEnvironment('MOCKUPS');

Future<void> _loadFonts() async {
  final inter = FontLoader('Inter');
  for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
    inter.addFont(rootBundle.load('assets/fonts/Inter-$w.otf'));
  }
  await inter.load();
  final root = Platform.environment['FLUTTER_ROOT'];
  if (root != null) {
    final icons = File(
      '$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    );
    if (icons.existsSync()) {
      final l = FontLoader('MaterialIcons')
        ..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())));
      await l.load();
    }
  }
}

Future<void> _shoot(
  WidgetTester tester,
  String name,
  Widget child, {
  Size size = const Size(1920, 1080),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  final key = GlobalKey();
  await tester.pumpWidget(
    RepaintBoundary(
      key: key,
      child: MaterialApp(
        theme: kellerkindTheme(),
        debugShowCheckedModeBanner: false,
        home: child,
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final out = File('docs/design/mockups/$name.png');
    out.parent.createSync(recursive: true);
    out.writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

void main() {
  testWidgets('render mockups', skip: !_enabled, (tester) async {
    await tester.runAsync(_loadFonts);
    addTearDown(tester.view.reset);

    await _shoot(
      tester,
      'training-overlay',
      TrainingHud(data: sampleHudData, background: const VideoStandIn()),
    );
    await _shoot(
      tester,
      'training-overlay-ohne-hinweis',
      TrainingHud(
        data: TrainingHudData(
          workoutName: 'Schwelle 3×5',
          ftp: 250,
          segments: sampleSegments,
          elapsed: const Duration(minutes: 33, seconds: 10),
          intervalName: 'Sprint 1 von 2',
          intervalRemaining: const Duration(seconds: 12),
          targetPower: 325,
          nextIntervalName: 'Erholung',
          nextTargetPower: 125,
          power: 331,
          heartRate: 171,
          cadence: 108,
          paused: true,
          trace: sampleTrace(250, const Duration(minutes: 33, seconds: 10)),
        ),
        background: const VideoStandIn(),
        panelOpacity: 0.85,
      ),
    );
    await _shoot(
      tester,
      'training-overlay-1280',
      TrainingHud(data: sampleHudData, background: const VideoStandIn()),
      size: const Size(1280, 720),
    );
    // Tiles moved by the rider and scaled up (overlay mode).
    final moved = HudLayout()
      ..applyJson({
        'scale': 1.25,
        'opacity': 0.8,
        'tiles': {
          'power': [0.02, 0.35],
          'heartRate': [0.02, 0.52],
          'cue': [0.62, 0.12],
          'total': [0.4, 0.02],
        },
      });
    await _shoot(
      tester,
      'training-overlay-verschoben',
      TrainingHud(
        data: sampleHudData,
        background: const VideoStandIn(),
        layout: moved,
      ),
    );
    await _shoot(
      tester,
      'training-overlay-minimal',
      TrainingHud(
        data: sampleHudData,
        background: const VideoStandIn(),
        layout: HudLayout()..style = HudStyle.minimal,
      ),
    );
    await _shoot(
      tester,
      'training-overlay-klein',
      Scaffold(body: CompactHud(data: sampleHudData)),
      size: const Size(480, 270),
    );
    await _shoot(
      tester,
      'komponenten',
      const Scaffold(body: ComponentSheet()),
      size: const Size(1280, 980),
    );
  });
}
