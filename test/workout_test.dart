import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kellerkind/workouts/workout.dart';
import 'package:kellerkind/workouts/workout_library.dart';

Map<String, dynamic> _doc(List<Map<String, dynamic>> workouts) => {
      'formatVersion': 1,
      'source': {'name': 'Test', 'url': '', 'license': 'MIT', 'attribution': ''},
      'workouts': workouts,
    };

void main() {
  group('Workout', () {
    final w = parseWorkoutFile(_doc([
      {
        'id': 't1',
        'name': 'Test',
        'category': 'threshold',
        'segments': [
          {'durationSec': 100, 'powerStart': 0.5, 'powerEnd': 0.7, 'kind': 'warmup'},
          {'durationSec': 60, 'powerStart': 1.0, 'powerEnd': 1.0, 'kind': 'work'},
          {'durationSec': 30, 'powerStart': null, 'powerEnd': null, 'kind': 'free'},
        ],
        'cues': [
          {'atSec': 100, 'text': 'Los', 'durationSec': 5},
          {'atSec': 0, 'text': 'Hallo', 'durationSec': 10},
        ],
      }
    ])).single;

    test('Dauer ist die Summe der Segmente', () {
      expect(w.durationSec, 190);
    });

    test('Rampe wird linear interpoliert', () {
      expect(w.targetAt(0), closeTo(0.5, 1e-9));
      expect(w.targetAt(50), closeTo(0.6, 1e-9));
      expect(w.targetAt(120), 1.0);
      expect(w.targetWattsAt(120, 250), 250);
    });

    test('freie Fahrt und Ende haben kein Ziel', () {
      expect(w.targetAt(170), isNull);
      expect(w.targetAt(190), isNull);
      expect(w.segmentAt(190), isNull);
    });

    test('Hinweise sind sortiert und zeitlich begrenzt', () {
      expect(w.cues.first.text, 'Hallo');
      expect(w.cueAt(3)?.text, 'Hallo');
      expect(w.cueAt(50), isNull);
      expect(w.cueAt(102)?.text, 'Los');
      expect(w.cueAt(106), isNull);
    });

    test('falsche Format-Version wird abgelehnt', () {
      expect(() => parseWorkoutFile({...(_doc([])), 'formatVersion': 2}),
          throwsFormatException);
    });
  });

  group('mitgelieferte Bibliothek', () {
    for (final path in WorkoutLibrary.assetFiles) {
      test(path, () {
        final doc = jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;
        final ws = parseWorkoutFile(doc);
        expect(ws, isNotEmpty);
        expect(ws.first.source.license, isNotEmpty);
        final ids = <String>{};
        for (final w in ws) {
          expect(ids.add(w.id), isTrue, reason: 'doppelte ID ${w.id}');
          expect(w.name, isNotEmpty);
          expect(w.durationSec, greaterThan(10 * 60), reason: w.id);
          for (final s in w.segments) {
            if (s.isFree) continue;
            expect(s.powerStart, inInclusiveRange(0.2, 3.0), reason: w.id);
            expect(s.powerEnd, inInclusiveRange(0.2, 3.0), reason: w.id);
          }
          for (final c in w.cues) {
            expect(c.atSec, inInclusiveRange(0, w.durationSec - 1), reason: w.id);
            expect(c.text, isNotEmpty);
          }
        }
      });
    }
  });
}
