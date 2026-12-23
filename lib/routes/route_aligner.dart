import 'dart:async';
import 'dart:isolate';

import 'package:flutter/foundation.dart';

import 'environment/elevation_grid.dart';
import 'environment/environment_loader.dart';
import 'road_matcher.dart';
import 'route_profile.dart';
import 'surveyed_heights.dart';

/// [route] with its track on the roads and paths of the map, and there with
/// the surveyed heights of the terrain. The length stays that of the
/// recording. What was done before is not done again.
///
/// Null if the map can't be loaded within [patience]; the route can be ridden
/// as recorded then. If only the heights are missing, `surveyedShare` stays
/// null. Map tiles loaded by then are kept in [source], so the next try gets
/// further.
Future<RouteProfile?> alignToRoads(
  RouteProfile route,
  EnvironmentSource source, {
  Duration patience = const Duration(seconds: 20),
}) async {
  final track = route.track;
  if (track == null) return null;
  final matched = await _patiently(patience, 'Strecke angleichen', (
    cancelled,
  ) async {
    final tiles = tilesForMatching(track).toList();
    final map = <TileId, Uint8List>{};
    var next = 0;
    Future<void> worker() async {
      while (next < tiles.length && !cancelled()) {
        final id = tiles[next++];
        map[id] = await source.map(id);
      }
    }

    await Future.wait([
      for (var i = 0; i < EnvironmentSource.parallel; i++) worker(),
    ]);
    if (cancelled()) throw TimeoutException('Karte');
    return _match(track, map);
  });
  if (matched == null) return null;
  // An aligned track stays as it is; then only the kind of ground is new.
  final aligned = route.roadShare == null
      ? route.onRoads(matched.track, matched.onRoads)
      : route;
  if (aligned.surveyedShare != null) return aligned;
  final survey = await _patiently(
    patience,
    'Höhen laden',
    (cancelled) => loadSurvey(aligned.track!, source, cancelled: cancelled),
  );
  return survey == null ? aligned : useSurvey(aligned, survey, matched.ground);
}

/// The result of [work], or null if it fails or takes too long.
Future<T?> _patiently<T>(
  Duration patience,
  String what,
  Future<T> Function(bool Function() cancelled) work,
) async {
  var givenUp = false;
  try {
    return await work(() => givenUp).timeout(patience);
  } on Object catch (e) {
    debugPrint('$what fehlgeschlagen: $e');
    return null;
  } finally {
    givenUp = true;
  }
}

/// On its own, so the isolate gets only the data.
Future<MatchedTrack> _match(RouteTrack track, Map<TileId, Uint8List> map) =>
    Isolate.run(() => matchToRoads(track, map));
