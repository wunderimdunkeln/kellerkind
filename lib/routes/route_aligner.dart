import 'dart:async';
import 'dart:isolate';

import 'package:flutter/foundation.dart';

import 'environment/elevation_grid.dart';
import 'environment/environment_loader.dart';
import 'road_matcher.dart';
import 'route_profile.dart';

/// [route] with its track on the roads and paths of the map. Elevation and
/// length stay those of the recording.
///
/// Null if the map can't be loaded within [patience]; the route can be ridden
/// as recorded then. What was loaded by then is kept in [source], so the next
/// try gets further.
Future<RouteProfile?> alignToRoads(
  RouteProfile route,
  EnvironmentSource source, {
  Duration patience = const Duration(seconds: 20),
}) async {
  final track = route.track;
  if (track == null) return null;
  var givenUp = false;
  Future<RouteProfile> work() async {
    final tiles = tilesForMatching(track).toList();
    final map = <TileId, Uint8List>{};
    var next = 0;
    Future<void> worker() async {
      while (next < tiles.length && !givenUp) {
        final id = tiles[next++];
        map[id] = await source.map(id);
      }
    }

    await Future.wait([
      for (var i = 0; i < EnvironmentSource.parallel; i++) worker(),
    ]);
    if (givenUp) throw TimeoutException('Karte');
    final found = await _match(track, map);
    return route.onRoads(found.track, found.onRoads);
  }

  try {
    return await work().timeout(patience);
  } on Object catch (e) {
    debugPrint('Strecke angleichen fehlgeschlagen: $e');
    return null;
  } finally {
    givenUp = true;
  }
}

/// On its own, so the isolate gets only the data.
Future<({RouteTrack track, double onRoads})> _match(
  RouteTrack track,
  Map<TileId, Uint8List> map,
) => Isolate.run(() => matchToRoads(track, map));
