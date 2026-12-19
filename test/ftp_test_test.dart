import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kellerkind/app_state.dart';
import 'package:kellerkind/coach/ftp_test.dart';
import 'package:kellerkind/coach/history.dart';
import 'package:kellerkind/player/ramp_test_guard.dart';
import 'package:kellerkind/player/trainer_target.dart';
import 'package:kellerkind/player/workout_player.dart';
import 'package:kellerkind/theme/kellerkind_theme.dart';
import 'package:kellerkind/ui/coach/ftp_test_card.dart';
import 'package:kellerkind/workouts/workout.dart';
import 'package:material_ui/material_ui.dart';

final Map<String, Workout> _byId = {
  for (final f in ['kellerkind', 'vekta'])
    for (final w in parseWorkoutFile(
      jsonDecode(File('assets/workouts/$f.json').readAsStringSync())
          as Map<String, dynamic>,
    ))
      w.id: w,
};

Workout _w(String id) => _byId[id]!;

/// Start second of each segment.
List<int> _starts(Workout w) {
  final out = <int>[];
  var t = 0;
  for (final s in w.segments) {
    out.add(t);
    t += s.durationSec;
  }
  return out;
}

/// A ride over the whole workout: free blocks at [free] watts (one value
/// per free block, in order), everything else at 150 W.
List<({int t, int? power})> _ride(Workout w, List<int> free) {
  final out = <({int t, int? power})>[];
  var t = 0, i = 0;
  for (final s in w.segments) {
    final p = s.isFree && s.durationSec >= 60 ? free[i++] : 150;
    for (var k = 0; k < s.durationSec; k++) {
      out.add((t: t++, power: p));
    }
  }
  return out;
}

class _Trainer implements TrainerTarget {
  @override
  bool trainerReady = true;
  @override
  Future<void> setTargetPower(int watts) async {}
  @override
  Future<void> setFreeRide() async {}
}

void main() {
  test('alle Test-Workouts der Zuordnung gibt es', () {
    for (final id in ftpTestMethods.keys) {
      expect(_byId[id]?.category, WorkoutCategory.test, reason: id);
    }
    expect(ftpTestMethodOf(_w('kk-test-5min')), isNull);
  });

  test('20-Minuten-Test: 95 % des Schnitts', () {
    final w = _w('kk-ftp-test-20');
    final r = evaluateFtpTest(w, _ride(w, [300]))!;
    expect(r.ftp, 285);
    expect(r.explanation, contains('300 W'));
  });

  test('20-Minuten-Test ohne vollen Block gibt keine FTP', () {
    final w = _w('kk-ftp-test-20');
    final block = _starts(w)[w.segments.indexWhere((s) => s.isFree)];
    final ride = _ride(w, [
      300,
    ]).where((s) => s.t < block + 600 || s.t >= block + 1200).toList();
    final r = evaluateFtpTest(w, ride)!;
    expect(r.hasFtp, isFalse);
    expect(r.explanation, contains('nicht vollständig'));
  });

  test('2×8: 90 % des besseren Blocks', () {
    final w = _w('kk-ftp-test-2x8');
    expect(evaluateFtpTest(w, _ride(w, [300, 320]))!.ftp, 288);
  });

  test('Leistungsprofil: 95 % der 20 Minuten', () {
    final w = _w('kk-leistungsprofil');
    // Freie Blöcke ab 60 s: 5 min, 20 min, 1 min.
    expect(evaluateFtpTest(w, _ride(w, [350, 280, 450]))!.ftp, 266);
  });

  test('CP-Test: Critical Power aus 3 und 12 Minuten', () {
    final w = _w('kk-cp-test');
    // 3 min bei 380 W, 12 min bei 300 W → CP = (300·720 − 380·180) / 540.
    final r = evaluateFtpTest(w, _ride(w, [380, 300]))!;
    expect(r.ftp, 273);
    expect(r.explanation, contains('W′'));
  });

  test('CP-Test mit 5 und 12 Minuten (Vekta)', () {
    final w = _w('vk-critical-power-cp-test');
    // CP = (290·720 − 330·300) / 420 ≈ 261.
    expect(evaluateFtpTest(w, _ride(w, [330, 290]))!.ftp, 261);
  });

  test('CP-Test: kürzerer Block schwächer → keine FTP', () {
    final w = _w('kk-cp-test');
    expect(evaluateFtpTest(w, _ride(w, [280, 300]))!.hasFtp, isFalse);
  });

  test('Langer Test: Schnitt über das Gefahrene, mindestens 35 min', () {
    final w = _w('kk-ftp-test-lang');
    final block = _starts(w)[w.segments.indexWhere((s) => s.isFree)];
    List<({int t, int? power})> upTo(int min) => _ride(w, [260])
        .where(
          (s) => s.t < block || s.t >= block + 3000 || s.t < block + min * 60,
        )
        .toList();
    expect(evaluateFtpTest(w, upTo(40))!.ftp, 260);
    expect(evaluateFtpTest(w, upTo(30))!.hasFtp, isFalse);
  });

  test('Rampentest: 75 % der besten Minute, auch nach Abbruch', () {
    final w = _w('kk-rampentest');
    final starts = _starts(w);
    final firstWork = w.segments.indexWhere((s) => s.kind == SegmentKind.work);
    // Stufen mit 200, 220, … W; nach 8 Stufen ist Schluss.
    final ride = <({int t, int? power})>[
      for (var i = 0; i < 8; i++)
        for (var k = 0; k < 60; k++)
          (t: starts[firstWork + i] + k, power: 200 + 20 * i),
    ];
    final r = evaluateFtpTest(w, ride)!;
    expect(r.ftp, 255); // 75 % von 340 W
  });

  test('Unplausible Werte werden nicht vorgeschlagen', () {
    final w = _w('kk-ftp-test-20');
    expect(evaluateFtpTest(w, _ride(w, [900]))!.hasFtp, isFalse);
  });

  group('Rampenabbruch', () {
    test('Detector: 15 s unter 50 % oder Stillstand', () {
      final d = RampAbortDetector();
      const s = Duration(seconds: 1);
      for (var i = 0; i < 15; i++) {
        expect(d.update(s, target: 300, power: 100, stopped: false), isFalse);
      }
      expect(d.update(s, target: 300, power: 100, stopped: false), isTrue);
      d.reset();
      // Ohne Leistungswert (Funkloch) läuft die Zeit nicht weiter.
      for (var i = 0; i < 30; i++) {
        expect(d.update(s, target: 300, power: null, stopped: false), isFalse);
      }
      expect(d.update(s, target: 300, power: 280, stopped: true), isTrue);
    });

    test('Player springt nach Abbruch ins Ausfahren', () {
      final w = _w('kk-rampentest');
      var power = 150;
      double cadence = 90;
      final player = WorkoutPlayer(
        workout: w,
        ftp: 250,
        trainer: _Trainer(),
        autoStart: false,
        readMetrics: () =>
            (power: power, cadence: cadence, heartRate: null, speed: null),
      );
      final guard = RampTestGuard(player);
      player.start();
      void ride(int sec) {
        for (var i = 0; i < sec * 4; i++) {
          player.advance(const Duration(milliseconds: 250));
        }
      }

      ride(5 * 60 + 90); // Aufwärmen und erste Stufen
      expect(player.currentSegment!.kind, SegmentKind.work);
      power = 60; // Beine sind leer, Trittfrequenz noch da
      ride(10);
      expect(guard.aborted, isFalse);
      ride(10);
      expect(guard.aborted, isTrue);
      expect(player.currentSegment!.kind, SegmentKind.cooldown);
      guard.dispose();
      player.dispose();
    });

    test('Wächter tut bei anderen Tests nichts', () {
      final player = WorkoutPlayer(
        workout: _w('kk-ftp-test-20'),
        ftp: 250,
        trainer: _Trainer(),
        autoStart: false,
        readMetrics: () => (power: 0, cadence: 0, heartRate: null, speed: null),
      );
      final guard = RampTestGuard(player);
      player.start();
      for (var i = 0; i < 40; i++) {
        player.advance(const Duration(seconds: 1));
      }
      expect(guard.aborted, isFalse);
      expect(player.elapsed, 40);
      player.dispose();
    });
  });

  test('CompletedRide speichert Test-FTP', () {
    final r = CompletedRide(
      date: DateTime.utc(2026, 12, 19, 8),
      workoutId: 'kk-ftp-test-20',
      category: WorkoutCategory.test,
      durationSec: 3600,
      tss: 80,
      ftp: 250,
      testFtp: 265,
      testFtpAccepted: true,
    );
    final back = CompletedRide.fromJson(r.toJson());
    expect((back.ftp, back.testFtp, back.testFtpAccepted), (250, 265, true));
    expect(TrainingHistory([back]).ftpTests, hasLength(1));
    final old = CompletedRide.fromJson({
      'date': '2026-12-01T08:00:00.000Z',
      'category': 'sweetspot',
      'durationSec': 3600,
      'tss': 60,
    });
    expect(old.testFtp, isNull);
    expect(old.testFtpAccepted, isFalse);
  });

  testWidgets('Karte übernimmt die neue FTP und kann es rückgängig machen', (
    tester,
  ) async {
    final w = _w('kk-ftp-test-20');
    final app = AppState();
    app.ftp.value = 250;
    final player = WorkoutPlayer(
      workout: w,
      ftp: 250,
      trainer: _Trainer(),
      autoStart: false,
      readMetrics: () =>
          (power: 300, cadence: 90, heartRate: null, speed: null),
    );
    player.start();
    for (var i = 0; i < w.durationSec + 1; i++) {
      player.advance(const Duration(seconds: 1));
    }
    expect(player.state, PlayerState.finished);
    app.history.value = TrainingHistory([
      CompletedRide(
        date: DateTime(2026, 11, 1),
        workoutId: 'kk-rampentest',
        category: WorkoutCategory.test,
        durationSec: 1500,
        tss: 40,
        testFtp: 240,
        testFtpAccepted: true,
      ),
    ]);

    await tester.pumpWidget(
      MaterialApp(
        theme: kellerkindTheme(),
        home: Scaffold(
          body: ListView(
            children: [FtpTestCard(app: app, player: player)],
          ),
        ),
      ),
    );
    expect(find.text('285 W'), findsOneWidget);
    await tester.tap(find.text('Neue FTP 285 W übernehmen'));
    await tester.pump();
    expect(app.ftp.value, 285);
    expect(find.textContaining('Übernommen'), findsOneWidget);
    await tester.tap(find.text('Rückgängig (250 W)'));
    await tester.pump();
    expect(app.ftp.value, 250);
    player.dispose();
  });
}
