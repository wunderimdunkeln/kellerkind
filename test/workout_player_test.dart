import 'package:flutter_test/flutter_test.dart';
import 'package:kellerkind/ble/ftms.dart';
import 'package:kellerkind/player/trainer_target.dart';
import 'package:kellerkind/player/workout_player.dart';
import 'package:kellerkind/workouts/workout.dart';

class FakeTrainer implements TrainerTarget {
  final List<String> log = [];
  @override
  bool trainerReady = true;
  @override
  Future<void> setTargetPower(int watts) async => log.add('erg $watts');
  @override
  Future<void> setFreeRide() async => log.add('free');
}

Workout _workout() => parseWorkoutFile({
  'formatVersion': 1,
  'source': {'name': 'T'},
  'workouts': [
    {
      'id': 'w',
      'name': 'W',
      'category': 'threshold',
      'segments': [
        {'durationSec': 10, 'powerStart': 0.5, 'powerEnd': 0.5},
        {'durationSec': 10, 'powerStart': 0.5, 'powerEnd': 1.0},
        {'durationSec': 10, 'powerStart': null, 'kind': 'free'},
      ],
      'cues': [
        {'atSec': 10, 'text': 'Rampe', 'durationSec': 5},
      ],
    },
  ],
}).single;

void main() {
  late FakeTrainer trainer;
  late WorkoutPlayer player;
  var power = 150;

  setUp(() {
    trainer = FakeTrainer();
    player = WorkoutPlayer(
      workout: _workout(),
      ftp: 200,
      trainer: trainer,
      readMetrics: () =>
          (power: power, cadence: 90.0, heartRate: 140, speed: 30.0),
    );
  });

  tearDown(() => player.dispose());

  void ride(int seconds) {
    for (var i = 0; i < seconds; i++) {
      player.advance(const Duration(seconds: 1));
    }
  }

  test('start sends the first ERG target', () {
    player.start();
    expect(player.state, PlayerState.running);
    expect(player.targetWatts, 100);
    expect(trainer.log, ['erg 100']);
  });

  test('steady segment sends no repeated commands', () {
    player.start();
    ride(5);
    expect(trainer.log, ['erg 100']);
  });

  test('ramp sends rising targets and shows cue', () {
    player.start();
    ride(14);
    expect(player.cueText, 'Rampe');
    expect(player.targetWatts, 140);
    expect(trainer.log.last, 'erg 140');
    ride(1);
    expect(player.cueText, isNull);
  });

  test('free segment leaves ERG mode once', () {
    player.start();
    ride(22);
    expect(player.targetWatts, isNull);
    expect(trainer.log.where((e) => e == 'free'), hasLength(1));
  });

  test('pause is recorded for the export', () {
    player.start();
    ride(3);
    player.pause();
    player.start();
    player.finish();
    expect(player.recording!.pauses, hasLength(1));
  });

  test('pause stops time and releases the trainer', () {
    player.start();
    ride(3);
    player.pause();
    player.advance(const Duration(seconds: 5));
    expect(player.elapsed, 3);
    expect(trainer.log.last, 'free');
    player.start();
    expect(trainer.log.last, 'erg 100');
  });

  test('skip jumps to next interval without recording skipped time', () {
    player.start();
    ride(2);
    player.skipSegment();
    expect(player.elapsed, 10);
    ride(1);
    expect(player.samples.map((s) => s.t), [0, 1, 10]);
  });

  test('intensity scales the target', () {
    player.start();
    player.adjustIntensity(10);
    expect(player.targetWatts, 110);
    expect(trainer.log.last, 'erg 110');
  });

  test('finishes at the end and summarises', () {
    power = 200;
    player.start();
    ride(31);
    expect(player.state, PlayerState.finished);
    final s = player.summary;
    expect(s.durationSec, 30);
    expect(s.avgPower, 200);
    expect(s.normalizedPower, 200);
    expect(s.avgHeartRate, 140);
    expect(s.tss, 1); // 30 s at FTP = 0.83 TSS
    final rec = player.recording!;
    expect(rec.samples, hasLength(30));
    expect(rec.name, 'W');
    expect(rec.ftpWatts, 200);
  });

  test('without a trainer nothing is sent', () {
    trainer.trainerReady = false;
    player.start();
    ride(25);
    expect(trainer.log, isEmpty);
  });

  test('flatRoad command layout', () {
    expect(FtmsCommands.flatRoad(), [0x11, 0, 0, 0, 0, 40, 51]);
  });
}
