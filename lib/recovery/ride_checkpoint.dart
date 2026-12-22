/// Crash safety for a running ride.
///
/// While riding, [RideCheckpointer] writes the ride to
/// `rides/inprogress.json` in the app's data folder every 30 s and at
/// every pause. When the ride ends normally the finished ride is saved as a
/// FIT file next to it and the checkpoint is deleted. If the app crashes or
/// the window is closed mid-ride, the checkpoint stays, and the next start
/// offers to continue or save it (see `ride_recovery_prompt.dart`).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../export/fit_encoder.dart';
import '../export/ride_recording.dart';
import '../export/speed_profile.dart';
import '../player/trainer_target.dart';
import '../player/workout_player.dart';
import '../routes/route_checkpoint.dart';
import '../routes/route_profile.dart';
import '../routes/workout_route.dart';
import '../workouts/workout.dart';

/// A running ride, frozen for recovery.
class RideCheckpoint {
  RideCheckpoint({
    required this.savedAt,
    required this.workout,
    required this.ftp,
    required this.elapsed,
    required this.intensity,
    required this.samples,
    required this.recorder,
    this.route,
    this.ridden = 0,
    this.climbed = 0,
  });

  static const formatVersion = 1;

  final DateTime savedAt;

  /// Stored whole: coach workouts are generated and not in the library.
  final Workout workout;
  final int ftp;

  /// Workout seconds reached, including skipped time.
  final double elapsed;
  final double intensity;
  final List<PlayerSample> samples;

  /// [RideRecorder.toJson] of the full recording.
  final Map<String, dynamic> recorder;

  /// The route the workout is ridden on, if any, with the metres ridden and
  /// climbed on it.
  final RouteProfile? route;
  final double ridden;
  final double climbed;

  /// Ridden time in seconds (one sample per second).
  int get riddenSec => samples.length;

  factory RideCheckpoint.of(WorkoutPlayer p, {DateTime? now}) => RideCheckpoint(
    savedAt: now ?? DateTime.now(),
    workout: p.workout,
    ftp: p.ftp,
    elapsed: p.elapsed,
    intensity: p.intensity,
    samples: List.of(p.samples),
    recorder: p.recorder.toJson(),
    route: p.route?.route,
    ridden: p.route?.ridden ?? 0,
    climbed: p.route?.climbed ?? 0,
  );

  /// A paused player at the checkpoint; call `start()` to ride on.
  /// [physics] sets the speed on the [route].
  WorkoutPlayer toPlayer({
    required TrainerTarget trainer,
    required ({int? power, double? cadence, int? heartRate, double? speed})
    Function()
    readMetrics,
    SpeedProfile? physics,
    DateTime Function()? clock,
  }) => WorkoutPlayer(
    workout: workout,
    ftp: ftp,
    trainer: trainer,
    readMetrics: readMetrics,
    route: route == null
        ? null
        : (WorkoutRoute(
            route: route!,
            physics: physics ?? SpeedProfile.standard(),
          )..restore(ridden: ridden, climbed: climbed)),
    recorder: RideRecorder.fromJson(recorder, pausedAt: savedAt, clock: clock),
  )..restore(elapsed: elapsed, intensity: intensity, samples: samples);

  Map<String, dynamic> toJson() => {
    'formatVersion': formatVersion,
    'savedAt': savedAt.millisecondsSinceEpoch,
    'workout': workoutToJson(workout),
    'ftp': ftp,
    'elapsed': elapsed,
    'intensity': intensity,
    // [t, target, power, cadence, heart rate]
    'samples': [
      for (final s in samples) [s.t, s.target, s.power, s.cadence, s.heartRate],
    ],
    'recorder': recorder,
    if (route != null) ...{
      'route': route!.toJson(),
      'ridden': ridden,
      'climbed': climbed,
    },
  };

  factory RideCheckpoint.fromJson(Map<String, dynamic> j) {
    if (j['formatVersion'] != formatVersion) {
      throw FormatException('Unbekannte Version: ${j['formatVersion']}');
    }
    final w = j['workout'] as Map<String, dynamic>;
    return RideCheckpoint(
      savedAt: DateTime.fromMillisecondsSinceEpoch(j['savedAt'] as int),
      workout: Workout.fromJson(
        w,
        WorkoutSource.fromJson(w['source'] as Map<String, dynamic>),
      ),
      ftp: j['ftp'] as int,
      elapsed: (j['elapsed'] as num).toDouble(),
      intensity: (j['intensity'] as num).toDouble(),
      samples: [
        for (final x in j['samples'] as List)
          PlayerSample(
            t: (x as List)[0] as int,
            target: (x[1] as num?)?.toInt(),
            power: (x[2] as num?)?.toInt(),
            cadence: (x[3] as num?)?.toDouble(),
            heartRate: (x[4] as num?)?.toInt(),
          ),
      ],
      recorder: j['recorder'] as Map<String, dynamic>,
      route: switch (j['route']) {
        final Map<String, dynamic> r => RouteProfile.fromJson(r),
        _ => null,
      },
      ridden: (j['ridden'] as num?)?.toDouble() ?? 0,
      climbed: (j['climbed'] as num?)?.toDouble() ?? 0,
    );
  }
}

/// Same shape as the library files (`assets/workouts/README.md`), plus the
/// source, so [Workout.fromJson] reads it back.
Map<String, dynamic> workoutToJson(Workout w) => {
  'id': w.id,
  'name': w.name,
  'category': w.category.name,
  'description': w.description,
  'tss': ?w.tss,
  'intensityFactor': ?w.intensityFactor,
  'segments': [
    for (final s in w.segments)
      {
        'durationSec': s.durationSec,
        'powerStart': s.powerStart,
        'powerEnd': s.powerEnd,
        'kind': s.kind.name,
        'cadence': ?s.cadence,
      },
  ],
  'cues': [
    for (final c in w.cues)
      {'atSec': c.atSec, 'text': c.text, 'durationSec': c.durationSec},
  ],
  'source': {
    'name': w.source.name,
    'url': w.source.url,
    'license': w.source.license,
    'attribution': w.source.attribution,
  },
};

/// The `rides` folder: the checkpoint of the running ride and the FIT
/// files of finished rides.
class RideStore {
  RideStore(this.dir);

  final Directory dir;

  File get _checkpoint => File('${dir.path}/inprogress.json');
  File get _routeCheckpoint => File('${dir.path}/inprogress-route.json');

  /// Writes to a temporary file first, so a crash mid-write leaves the
  /// previous checkpoint intact.
  Future<void> saveCheckpoint(RideCheckpoint c) =>
      _save(_checkpoint, c.toJson());

  Future<void> saveRouteCheckpoint(RouteCheckpoint c) =>
      _save(_routeCheckpoint, c.toJson());

  Future<void> _save(File f, Map<String, dynamic> json) async {
    await dir.create(recursive: true);
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(jsonEncode(json), flush: true);
    await tmp.rename(f.path);
  }

  /// The checkpoint of an interrupted ride, or null. An unreadable file is
  /// kept as `inprogress.broken.json` and reported as none.
  Future<RideCheckpoint?> loadCheckpoint() =>
      _load(_checkpoint, RideCheckpoint.fromJson);

  /// The same for an interrupted ride on a route.
  Future<RouteCheckpoint?> loadRouteCheckpoint() =>
      _load(_routeCheckpoint, RouteCheckpoint.fromJson);

  Future<T?> _load<T>(File f, T Function(Map<String, dynamic>) parse) async {
    if (!await f.exists()) return null;
    try {
      final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      return parse(j);
    } catch (e) {
      debugPrint('Checkpoint unlesbar: $e');
      try {
        await f.rename(f.path.replaceFirst(RegExp(r'\.json$'), '.broken.json'));
      } catch (_) {}
      return null;
    }
  }

  Future<void> clearCheckpoint() => _clear(_checkpoint);

  Future<void> clearRouteCheckpoint() => _clear(_routeCheckpoint);

  Future<void> _clear(File f) async {
    try {
      await f.delete();
    } on PathNotFoundException {
      // Nothing to delete.
    }
  }

  /// Saves a finished ride as FIT, e.g. `2026-12-19_0812_Sweet-Spot-3x15.fit`.
  Future<File> archive(RideRecording ride) async {
    await dir.create(recursive: true);
    final f = File('${dir.path}/${archiveName(ride)}');
    await f.writeAsBytes(FitEncoder.encode(ride), flush: true);
    return f;
  }

  @visibleForTesting
  static String archiveName(RideRecording ride) {
    final t = ride.start.toLocal();
    String two(int x) => x.toString().padLeft(2, '0');
    final slug = (ride.name ?? 'Fahrt')
        .replaceAll(RegExp(r'[^A-Za-z0-9ÄÖÜäöüß]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    final date =
        '${t.year}-${two(t.month)}-${two(t.day)}_${two(t.hour)}${two(t.minute)}';
    return '${date}_${slug.isEmpty ? 'Fahrt' : slug}.fit';
  }
}

/// Watches a [WorkoutPlayer] and keeps the checkpoint up to date.
class RideCheckpointer {
  RideCheckpointer(
    this.player,
    this.store, {
    this.interval = const Duration(seconds: 30),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now {
    player.addListener(_onChange);
    _lastState = player.state;
    // A restored ride already has a checkpoint on disk.
    _owns = player.state != PlayerState.ready;
    _savedAt = player.elapsed;
  }

  final WorkoutPlayer player;
  final RideStore store;

  /// Ride time between two checkpoints.
  final Duration interval;
  final DateTime Function() _clock;

  late PlayerState _lastState;
  double _savedAt = 0;
  bool _done = false;

  /// Whether the checkpoint on disk belongs to this ride.
  bool _owns = false;
  Future<void> _queue = Future.value();

  /// The FIT file of the finished ride, once written.
  File? archived;

  void _onChange() {
    final state = player.state;
    final changed = state != _lastState;
    _lastState = state;
    switch (state) {
      case PlayerState.ready:
        return;
      case PlayerState.finished:
        if (!_done) _finish();
      case PlayerState.paused:
        if (changed) save();
      case PlayerState.running:
        if (player.elapsed - _savedAt >= interval.inSeconds) save();
    }
  }

  /// Writes a checkpoint now (also before the window closes). Writes run
  /// one after another; the last one wins.
  Future<void> save() {
    if (_done || player.state == PlayerState.ready) return _queue;
    if (player.state == PlayerState.finished) return _queue;
    _savedAt = player.elapsed;
    _owns = true;
    final c = RideCheckpoint.of(player, now: _clock());
    return _run(() => store.saveCheckpoint(c));
  }

  void _finish() {
    _done = true;
    final ride = player.recording;
    if (!_owns && (ride == null || ride.samples.isEmpty)) return;
    _run(() async {
      if (ride != null && ride.samples.isNotEmpty) {
        archived = await store.archive(ride);
      }
      await store.clearCheckpoint();
    });
  }

  Future<void> _run(Future<void> Function() job) {
    _queue = _queue.then((_) => job()).catchError((Object e) {
      debugPrint('Fahrt zwischenspeichern fehlgeschlagen: $e');
    });
    return _queue;
  }

  /// Waits for pending writes, e.g. in tests or before quitting.
  Future<void> get idle => _queue;

  void dispose() => player.removeListener(_onChange);
}
