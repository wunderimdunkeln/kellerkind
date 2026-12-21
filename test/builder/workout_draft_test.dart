import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kellerkind/builder/custom_workouts.dart';
import 'package:kellerkind/builder/workout_draft.dart';
import 'package:kellerkind/recovery/ride_checkpoint.dart';
import 'package:kellerkind/workouts/workout.dart';
import 'package:kellerkind/workouts/workout_library.dart';

WorkoutDraft _draft(String id, {String name = 'Test'}) => WorkoutDraft(
  id: id,
  name: name,
  blocks: [
    DraftBlock.single(DraftStep.of(SegmentKind.warmup)),
    DraftBlock.intervals(),
    DraftBlock.single(DraftStep.of(SegmentKind.free)),
  ],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Serien werden ausgerollt, freie Fahrt hat keine Leistung', () {
    final w = _draft('a').build();
    expect(w.segments, hasLength(1 + 3 * 2 + 1));
    expect(w.durationSec, 600 + 3 * (480 + 240) + 300);
    expect(w.targetAt(0), 0.45);
    expect(w.targetAt(600), 0.9);
    expect(w.targetAt(600 + 480), 0.55);
    expect(w.segments.last.isFree, isTrue);
    expect(w.category, WorkoutCategory.sweetspot);
    expect(w.tss, greaterThan(0));
    expect(w.source.name, 'Selbst gebaut');
  });

  test('Hinweise: je Runde, ohne Überlappung, im Schritt gehalten', () {
    final step = DraftStep(
      durationSec: 30,
      powerStart: 1.2,
      kind: SegmentKind.work,
      cues: const [
        DraftCue(text: 'Los'),
        DraftCue(offsetSec: 5, text: 'Weiter'),
        DraftCue(offsetSec: 500, text: 'Ende'),
        DraftCue(offsetSec: 3, text: '   '),
      ],
    );
    final w = WorkoutDraft(
      id: 'x',
      blocks: [
        DraftBlock(repeat: 2, steps: [step]),
      ],
    ).build();
    expect(
      [for (final c in w.cues) (c.atSec, c.text, c.durationSec)],
      [
        (0, 'Los', 5),
        (5, 'Weiter', 12),
        (18, 'Ende', 12),
        (30, 'Los', 5),
        (35, 'Weiter', 12),
        (48, 'Ende', 12),
      ],
    );
  });

  test('Dauer lesen', () {
    expect(parseDuration('8'), 480);
    expect(parseDuration('1,5 min'), 90);
    expect(parseDuration('8:30'), 510);
    expect(parseDuration('1:05:00'), 3900);
    expect(parseDuration('45s'), 45);
    for (final bad in ['', 'abc', '8:', '8:75', '1:75:00', '-3']) {
      expect(parseDuration(bad), isNull, reason: bad);
    }
  });

  test('Kategorie folgt der härtesten nennenswerten Belastung', () {
    WorkoutCategory of(int sec, double p) => suggestCategory([
      WorkoutSegment(
        durationSec: sec,
        powerStart: p,
        powerEnd: p,
        kind: SegmentKind.work,
      ),
    ]);
    expect(of(3600, 0.5), WorkoutCategory.recovery);
    expect(of(3600, 0.65), WorkoutCategory.endurance);
    expect(of(1200, 0.8), WorkoutCategory.tempo);
    expect(of(1200, 1.0), WorkoutCategory.threshold);
    expect(of(600, 1.15), WorkoutCategory.vo2max);
    expect(of(60, 2.0), WorkoutCategory.sprint);
  });

  test('Kopie jedes Bibliotheks-Workouts fährt sich gleich', () async {
    final lib = await WorkoutLibrary.load();
    var series = 0;
    for (final w in lib.workouts) {
      final draft = WorkoutDraft.from(w, id: 'copy');
      if (draft.blocks.any((b) => b.repeat > 1)) series++;
      final c = draft.build();
      expect(c.durationSec, w.durationSec, reason: w.id);
      expect(
        [
          for (final s in c.segments)
            (s.durationSec, s.powerStart, s.powerEnd, s.cadence),
        ],
        [
          for (final s in w.segments)
            (s.durationSec, s.powerStart, s.powerEnd, s.cadence),
        ],
        reason: w.id,
      );
      expect(
        [for (final x in c.cues) x.text],
        [for (final x in w.cues) x.text],
        reason: w.id,
      );
      expect(c.category, isNot(WorkoutCategory.test));
    }
    expect(series, greaterThan(100));
  });

  test('JSON hin und zurück, auch über die Absturzsicherung', () {
    final d = _draft('a');
    final again = WorkoutDraft.fromJson(
      jsonDecode(jsonEncode(d.toJson())) as Map<String, dynamic>,
    );
    expect(jsonEncode(again.toJson()), jsonEncode(d.toJson()));
    final w = d.build();
    final restored = Workout.fromJson(
      jsonDecode(jsonEncode(workoutToJson(w))) as Map<String, dynamic>,
      customWorkoutSource,
    );
    expect(jsonEncode(workoutToJson(restored)), jsonEncode(workoutToJson(w)));
  });

  group('Speicher', () {
    late Directory dir;
    late File file;
    setUp(() {
      dir = Directory.systemTemp.createTempSync('kk_custom');
      file = File('${dir.path}/custom_workouts.json');
    });
    tearDown(() => dir.deleteSync(recursive: true));

    test('speichert, ersetzt, löscht und lädt wieder', () async {
      final store = CustomWorkouts(file: file);
      await store.load();
      await Future.wait([
        store.save(_draft('a')),
        store.save(_draft('b', name: 'Zwei')),
      ]);
      await store.save(_draft('a', name: 'Neu'));
      expect([for (final w in store.workouts) w.name], ['Zwei', 'Neu']);
      await store.delete('b');

      final again = CustomWorkouts(file: file);
      await again.load();
      expect([for (final w in again.workouts) w.name], ['Neu']);
      expect(again.draftOf('a')!.blocks[1].repeat, 3);
    });

    test('kaputte Datei wird beiseitegelegt, nicht überschrieben', () async {
      file.writeAsStringSync('{kaputt');
      final store = CustomWorkouts(file: file);
      await store.load();
      expect(store.workouts, isEmpty);
      await store.save(_draft('a'));
      final broken = dir.listSync().whereType<File>().singleWhere(
        (f) => f.path.endsWith('.broken'),
      );
      expect(broken.readAsStringSync(), '{kaputt');
    });

    test('ein unlesbarer Eintrag bleibt in der Datei', () async {
      file.writeAsStringSync(
        jsonEncode({
          'formatVersion': 1,
          'workouts': [
            _draft('a').toJson(),
            {'id': 'zukunft', 'blocks': 'neu'},
          ],
        }),
      );
      final store = CustomWorkouts(file: file);
      await store.load();
      expect(store.workouts, hasLength(1));
      await store.save(_draft('b'));
      expect(file.readAsStringSync(), contains('zukunft'));
    });

    test('Schreibfehler lässt die Liste unverändert', () async {
      // Der Zielordner ist eine Datei.
      File('${dir.path}/x').writeAsStringSync('');
      final store = CustomWorkouts(file: File('${dir.path}/x/c.json'));
      await expectLater(
        store.save(_draft('a')),
        throwsA(isA<FileSystemException>()),
      );
      expect(store.workouts, isEmpty);
    });
  });
}
