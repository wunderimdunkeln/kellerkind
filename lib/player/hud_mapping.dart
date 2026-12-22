import '../ui/training/hud_data.dart';
import '../workouts/workout.dart';
import 'workout_player.dart';

/// Free-ride blocks are drawn at this height in the profile.
const _freeRideFraction = 0.5;

List<HudSegment> hudSegmentsOf(Workout w) => [
  for (final s in w.segments)
    HudSegment(
      Duration(seconds: s.durationSec),
      s.powerStart ?? _freeRideFraction,
      s.powerEnd ?? _freeRideFraction,
    ),
];

String segmentName(WorkoutSegment s) {
  final base = switch (s.kind) {
    SegmentKind.warmup => 'Aufwärmen',
    SegmentKind.work => 'Intervall',
    SegmentKind.recovery => 'Erholung',
    SegmentKind.cooldown => 'Ausfahren',
    SegmentKind.free => 'Freie Fahrt',
  };
  if (s.isFree && s.kind != SegmentKind.free) return '$base · frei';
  return s.cadence == null ? base : '$base · ${s.cadence} rpm';
}

Duration _secs(double s) => Duration(milliseconds: (s * 1000).round());

/// Snapshot of the player for the training overlay. Built once per frame.
TrainingHudData hudDataOf(
  WorkoutPlayer p,
  List<HudSegment> segments, {
  int? power,
  int? heartRate,
  double? cadence,
}) {
  final seg = p.currentSegment;
  final next = p.nextSegment;
  return TrainingHudData(
    workoutName: p.workout.name,
    ftp: p.ftp,
    segments: segments,
    elapsed: _secs(p.elapsed.clamp(0, p.workout.durationSec.toDouble())),
    intervalName: seg == null ? 'Ende' : segmentName(seg),
    intervalRemaining: _secs(p.segmentRemaining),
    targetPower: p.targetWatts ?? 0,
    nextIntervalName: next == null ? null : segmentName(next),
    nextTargetPower: p.nextTargetWatts,
    power: power,
    heartRate: heartRate,
    cadence: cadence,
    cue: p.connectionLost
        ? (p.trainerBack
              ? 'Trainer wieder verbunden. Lostreten oder Start drücken, '
                    'dann geht es weiter.'
              : 'Verbindung zum Trainer verloren, Workout pausiert. '
                    'Ich verbinde neu …')
        : p.stopped
        ? 'Widerstand gesenkt: einfach wieder antreten, danach steigt '
              'die Leistung sanft auf ${p.targetWatts ?? 0} W.'
        : p.cueText,
    paused: p.state == PlayerState.paused,
    trace: [
      for (final s in p.samples)
        HudSample(s.t, power: s.power, heartRate: s.heartRate),
    ],
  );
}
