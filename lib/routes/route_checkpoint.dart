import 'dart:async';

import 'package:flutter/foundation.dart';

import '../export/ride_recording.dart' hide RideSummary;
import '../export/speed_profile.dart';
import '../player/trainer_target.dart';
import '../player/workout_player.dart' show PlayerSample, PlayerState;
import '../recovery/ride_checkpoint.dart';
import 'route_player.dart';
import 'route_profile.dart';

/// A ride on a route, frozen for crash recovery. The counterpart of
/// [RideCheckpoint] for workouts.
class RouteCheckpoint {
  const RouteCheckpoint({
    required this.savedAt,
    required this.route,
    required this.ftp,
    required this.distance,
    required this.elapsed,
    required this.climbed,
    required this.samples,
    required this.recorder,
  });

  static const formatVersion = 1;

  final DateTime savedAt;
  final RouteProfile route;
  final int ftp;
  final double distance;
  final double elapsed;
  final double climbed;
  final List<PlayerSample> samples;

  /// [RideRecorder.toJson] of the full recording.
  final Map<String, dynamic> recorder;

  factory RouteCheckpoint.of(RoutePlayer p, {DateTime? now}) => RouteCheckpoint(
    savedAt: now ?? DateTime.now(),
    route: p.route,
    ftp: p.ftp,
    distance: p.distance,
    elapsed: p.elapsed,
    climbed: p.climbed,
    samples: List.of(p.samples),
    recorder: p.recorder.toJson(),
  );

  /// A paused player where the ride stopped; `start()` rides on.
  RoutePlayer toPlayer({
    required GradeTarget trainer,
    required ({int? power, double? cadence, int? heartRate, double? speed})
    Function()
    readMetrics,
    required SpeedProfile physics,
    double trainerEffect = 1,
  }) =>
      RoutePlayer(
        route: route,
        ftp: ftp,
        trainer: trainer,
        readMetrics: readMetrics,
        physics: physics,
        trainerEffect: trainerEffect,
        recorder: RideRecorder.fromJson(recorder, pausedAt: savedAt),
      )..restore(
        distance: distance,
        elapsed: elapsed,
        climbed: climbed,
        samples: samples,
      );

  Map<String, dynamic> toJson() => {
    'formatVersion': formatVersion,
    'savedAt': savedAt.millisecondsSinceEpoch,
    'route': route.toJson(),
    'ftp': ftp,
    'distance': distance,
    'elapsed': elapsed,
    'climbed': climbed,
    // [power, cadence, heart rate], one per second
    'samples': [
      for (final s in samples) [s.power, s.cadence, s.heartRate],
    ],
    'recorder': recorder,
  };

  factory RouteCheckpoint.fromJson(Map<String, dynamic> j) {
    if (j['formatVersion'] != formatVersion) {
      throw FormatException('Unbekannte Version: ${j['formatVersion']}');
    }
    final samples = j['samples'] as List;
    return RouteCheckpoint(
      savedAt: DateTime.fromMillisecondsSinceEpoch(j['savedAt'] as int),
      route: RouteProfile.fromJson(j['route'] as Map<String, dynamic>),
      ftp: j['ftp'] as int,
      distance: (j['distance'] as num).toDouble(),
      elapsed: (j['elapsed'] as num).toDouble(),
      climbed: (j['climbed'] as num).toDouble(),
      samples: [
        for (final (i, x) in samples.cast<List<dynamic>>().indexed)
          PlayerSample(
            t: i,
            power: (x[0] as num?)?.toInt(),
            cadence: (x[1] as num?)?.toDouble(),
            heartRate: (x[2] as num?)?.toInt(),
          ),
      ],
      recorder: j['recorder'] as Map<String, dynamic>,
    );
  }
}

/// Saves a route ride every 30 s and at every pause, and as a FIT file at
/// the end, like [RideCheckpointer] does for workouts.
class RouteCheckpointer {
  RouteCheckpointer(this.player, this.store)
    : _lastState = player.state,
      _savedAt = player.elapsed,
      // A restored ride already has a checkpoint on disk.
      _owns = player.state != PlayerState.ready {
    player.addListener(_onChange);
  }

  static const interval = 30;

  final RoutePlayer player;
  final RideStore store;

  PlayerState _lastState;
  double _savedAt;
  bool _owns;
  bool _done = false;
  Future<void> _queue = Future.value();

  /// Waits for pending writes.
  Future<void> get idle => _queue;

  void _onChange() {
    final changed = player.state != _lastState;
    _lastState = player.state;
    switch (player.state) {
      case PlayerState.ready:
        return;
      case PlayerState.paused:
        if (changed) save();
      case PlayerState.running:
        if (player.elapsed - _savedAt >= interval) save();
      case PlayerState.finished:
        if (!_done) _finish();
    }
  }

  Future<void> save() {
    if (_done || player.state == PlayerState.ready) return _queue;
    _savedAt = player.elapsed;
    _owns = true;
    final c = RouteCheckpoint.of(player);
    return _run(() => store.saveRouteCheckpoint(c));
  }

  void _finish() {
    _done = true;
    final ride = player.recording;
    final ridden = ride != null && ride.samples.isNotEmpty;
    if (!_owns && !ridden) return;
    _run(() async {
      if (ridden) await store.archive(ride);
      await store.clearRouteCheckpoint();
    });
  }

  Future<void> _run(Future<void> Function() job) =>
      _queue = _queue.then((_) => job()).catchError((Object e) {
        debugPrint('Fahrt zwischenspeichern fehlgeschlagen: $e');
      });

  void dispose() => player.removeListener(_onChange);
}
