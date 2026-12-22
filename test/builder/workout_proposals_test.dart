import 'package:flutter_test/flutter_test.dart';
import 'package:kellerkind/builder/workout_proposals.dart';
import 'package:kellerkind/coach/difficulty.dart';
import 'package:kellerkind/workouts/workout.dart';
import 'package:kellerkind/workouts/workout_library.dart';

const _print = bool.fromEnvironment('PRINT');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ProposalEngine engine;
  setUpAll(() async {
    engine = ProposalEngine((await WorkoutLibrary.load()).workouts);
  });

  final categories = WorkoutCategory.values.where(
    (c) => c != WorkoutCategory.test,
  );

  for (final c in categories) {
    test('${c.label}: Dauer genau, fahrbar, im Zielbereich', () {
      var slowest = 0;
      for (final minutes in [20, 30, 45, 60, 90, 180]) {
        for (final h in ProposalHardness.values) {
          for (final style in ProposalStyle.values) {
            for (final own in [1.0, 3.0, 8.0]) {
              final r = ProposalRequest(
                category: c,
                minutes: minutes,
                hardness: h,
                style: style,
                ownLevel: own,
              );
              final clock = Stopwatch()..start();
              final list = engine.propose(r);
              if (clock.elapsedMilliseconds > slowest) {
                slowest = clock.elapsedMilliseconds;
              }
              final what = '${c.name} $minutes ${h.name} ${style.name} $own';
              expect(list, isNotEmpty, reason: what);
              expect(list.length, lessThanOrEqualTo(4), reason: what);
              for (final p in list) {
                if (_print && style == ProposalStyle.any && own == 3) {
                  // ignore: avoid_print
                  print(
                    '$what: ${p.workout.name} | Ziel '
                    '${r.targetLevel.toStringAsFixed(1)} ist '
                    '${p.level.toStringAsFixed(1)} TSS ${p.workout.tss} '
                    'W\' ${lowestReserve(p.workout.segments).toStringAsFixed(2)}',
                  );
                }
                expect(p.workout.durationSec, minutes * 60, reason: what);
                expect(p.workout.category, c);
                expect(p.workout.name, isNotEmpty);
                expect(
                  lowestReserve(p.workout.segments),
                  greaterThan(0.2),
                  reason: '$what ${p.workout.name}',
                );
                final top = p.workout.segments
                    .expand((s) => [s.powerStart!, s.powerEnd!])
                    .reduce((a, b) => a > b ? a : b);
                expect(top, greaterThanOrEqualTo(zoneFloor[c]! - 1e-9));
                expect(p.draft.blocks.every((b) => b.steps.isNotEmpty), isTrue);
              }
            }
          }
        }
      }
      // ignore: avoid_print
      if (_print) print('langsamste Anfrage ${c.name}: $slowest ms');
    });
  }

  test('Fordernd belastet mehr als leicht', () {
    for (final c in categories) {
      int tss(ProposalHardness h) => engine
          .propose(
            ProposalRequest(category: c, minutes: 75, hardness: h, ownLevel: 4),
          )
          .first
          .workout
          .tss!;
      expect(
        tss(ProposalHardness.hard),
        greaterThan(tss(ProposalHardness.easy)),
        reason: c.name,
      );
    }
  });

  test('Trainingslehre und Vorlagen, „Andere“ wiederholt nichts', () {
    const r = ProposalRequest(
      category: WorkoutCategory.vo2max,
      minutes: 60,
      hardness: ProposalHardness.fitting,
      ownLevel: 4,
    );
    final first = engine.propose(r);
    expect(first.where((p) => p.basedOn == null), hasLength(2));
    expect(first.where((p) => p.basedOn != null), hasLength(2));
    final seen = {for (final p in first) p.key};
    final second = engine.propose(r, exclude: seen);
    expect(second, isNotEmpty);
    expect(seen.intersection({for (final p in second) p.key}), isEmpty);
  });

  test('Reserve: 5 × 5 min bei 125 % geht nicht, 4 × 4 bei 110 % schon', () {
    List<WorkoutSegment> set(int n, int sec, double p) => [
      for (var i = 0; i < n; i++) ...[
        WorkoutSegment(
          durationSec: sec,
          powerStart: p,
          powerEnd: p,
          kind: SegmentKind.work,
        ),
        WorkoutSegment(
          durationSec: sec,
          powerStart: 0.5,
          powerEnd: 0.5,
          kind: SegmentKind.recovery,
        ),
      ],
    ];
    expect(lowestReserve(set(5, 300, 1.25)), lessThan(0));
    expect(lowestReserve(set(4, 240, 1.1)), greaterThan(0.5));
  });
}
