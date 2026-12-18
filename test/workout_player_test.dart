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
  double? cadence = 90;

  setUp(() {
    power = 150;
    cadence = 90;
    trainer = FakeTrainer();
    player = WorkoutPlayer(
      workout: _workout(),
      ftp: 200,
      trainer: trainer,
      readMetrics: () =>
          (power: power, cadence: cadence, heartRate: 140, speed: 30.0),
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

  Workout steps() => parseWorkoutFile({
    'formatVersion': 1,
    'source': {'name': 'T'},
    'workouts': [
      {
        'id': 's',
        'name': 'S',
        'category': 'vo2max',
        'segments': [
          {'durationSec': 20, 'powerStart': 0.5, 'powerEnd': 0.5},
          {'durationSec': 60, 'powerStart': 1.5, 'powerEnd': 1.5},
        ],
      },
    ],
  }).single;

  WorkoutPlayer stepPlayer({bool autoStart = true}) => WorkoutPlayer(
    workout: steps(),
    ftp: 200,
    trainer: trainer,
    autoStart: autoStart,
    readMetrics: () =>
        (power: power, cadence: cadence, heartRate: null, speed: null),
  );

  void tick(WorkoutPlayer p, int quarterSeconds) {
    for (var i = 0; i < quarterSeconds; i++) {
      p.advance(const Duration(milliseconds: 250));
    }
  }

  group('auto start', () {
    test('starts after a second of pedalling', () {
      final p = stepPlayer();
      cadence = 0;
      power = 0;
      tick(p, 8);
      expect(p.state, PlayerState.ready);
      cadence = 70;
      tick(p, 3);
      expect(p.state, PlayerState.ready);
      tick(p, 1);
      expect(p.state, PlayerState.running);
      expect(trainer.log, ['erg 100']);
      p.dispose();
    });

    test('a short crank nudge does not start', () {
      final p = stepPlayer();
      power = 0;
      cadence = 60;
      tick(p, 2);
      cadence = 0;
      tick(p, 2);
      cadence = 60;
      tick(p, 2);
      expect(p.state, PlayerState.ready);
      p.dispose();
    });

    test('power alone starts when there is no cadence', () {
      final p = stepPlayer();
      cadence = null;
      power = 120;
      tick(p, 4);
      expect(p.state, PlayerState.running);
      p.dispose();
    });

    test('can be switched off', () {
      final p = stepPlayer(autoStart: false);
      tick(p, 20);
      expect(p.state, PlayerState.ready);
      p.dispose();
    });
  });

  group('interval transitions', () {
    test('step up becomes a short ramp, not a jump', () {
      final p = stepPlayer()..start();
      tick(p, 79); // just before the 300 W block
      expect(p.commandedWatts, 100);
      tick(p, 4); // first second of the 300 W block
      expect(p.targetWatts, 300);
      expect(p.commandedWatts, closeTo(167, 1));
      tick(p, 4);
      expect(p.commandedWatts, closeTo(233, 1));
      tick(p, 4);
      expect(p.commandedWatts, 300);
      final sent = trainer.log
          .where((e) => e.startsWith('erg'))
          .map((e) => int.parse(e.substring(4)))
          .toList();
      for (var i = 1; i < sent.length; i++) {
        expect(sent[i] - sent[i - 1], lessThanOrEqualTo(17));
      }
      expect(sent.last, 300);
      p.dispose();
    });

    test('intensity nudges apply at once', () {
      final p = stepPlayer()..start();
      p.adjustIntensity(5);
      expect(trainer.log.last, 'erg 105');
      p.dispose();
    });
  });

  group('restart after stopping', () {
    test('drops the load when pedalling stops and ramps back up', () {
      final p = stepPlayer()..start();
      tick(p, 120); // 30 s, in the 300 W block
      expect(p.commandedWatts, 300);

      cadence = 0;
      power = 0;
      tick(p, 7);
      expect(p.stopped, isFalse);
      tick(p, 1); // 2 s without pedalling
      expect(p.stopped, isTrue);
      expect(p.commandedWatts, 60); // 30 % FTP
      expect(trainer.log.last, 'erg 60');

      cadence = 50;
      power = 80;
      tick(p, 4);
      expect(p.stopped, isFalse);
      tick(p, 16); // halfway up the 8 s climb from 60 W to 300 W
      expect(p.commandedWatts, closeTo(188, 2));
      tick(p, 16);
      expect(p.commandedWatts, 300);
      expect(trainer.log.last, 'erg 300');
      p.dispose();
    });

    test('workout time keeps running while stopped', () {
      final p = stepPlayer()..start();
      cadence = 0;
      power = 0;
      tick(p, 40);
      expect(p.elapsed, 10);
      expect(p.state, PlayerState.running);
      p.dispose();
    });

    test('restart load never exceeds the target', () {
      final p = stepPlayer()..start();
      expect(p.restartWatts, 60);
      final low = WorkoutPlayer(
        workout: steps(),
        ftp: 100,
        trainer: trainer,
        readMetrics: () =>
            (power: null, cadence: null, heartRate: null, speed: null),
      );
      expect(low.restartWatts, 40); // floor of 40 W, target is 50 W
      p.dispose();
      low.dispose();
    });
  });

  test('flatRoad command layout', () {
    expect(FtmsCommands.flatRoad(), [0x11, 0, 0, 0, 0, 40, 51]);
  });
}
