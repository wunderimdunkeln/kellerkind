import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../route_profile.dart';
import '../route_store.dart';
import 'elevation_grid.dart';
import 'environment_builder.dart';
import 'route_environment.dart';

/// Where map tiles and terrain come from. Both servers are free and need no
/// account.
class EnvironmentSource {
  EnvironmentSource({http.Client? client, this.timeout = _timeout})
    : _http = client ?? http.Client();

  static const _timeout = Duration(seconds: 30);

  final http.Client _http;
  final Duration timeout;

  /// OpenFreeMap: OpenStreetMap data in the OpenMapTiles schema. Its terms
  /// ask apps that store tiles for a name of their own and for at most
  /// [parallel] requests at once, 3,000 tiles and 50 MB per download.
  static Uri mapUri(TileId t) => Uri.parse(
    'https://tiles.openfreemap.org/planet/latest/${t.z}/${t.x}/${t.y}.pbf',
  );
  static const parallel = 4;
  static const maxMapTiles = 3000;
  static const maxMapBytes = 50 * 1000 * 1000;

  /// Terrain Tiles on AWS (Registry of Open Data).
  static Uri terrainUri(TileId t) => Uri.parse(
    'https://s3.amazonaws.com/elevation-tiles-prod/terrarium/'
    '${t.z}/${t.x}/${t.y}.png',
  );

  static const _headers = {'User-Agent': 'Kellerkind-Indoor-Cycling/1.0'};

  /// The last map tiles, so aligning a route and then drawing its
  /// surroundings loads them only once.
  final Map<TileId, Uint8List> _recent = {};
  int _recentBytes = 0;
  static const _keepBytes = 20 * 1000 * 1000;

  /// Empty where the server has no tile (open sea).
  Future<Uint8List> map(TileId t) async {
    final known = _recent[t];
    if (known != null) return known;
    final tile = await _loadMap(t);
    if (_recent[t] == null) {
      _recent[t] = tile;
      _recentBytes += tile.length;
      while (_recentBytes > _keepBytes) {
        _recentBytes -= _recent.remove(_recent.keys.first)!.length;
      }
    }
    return tile;
  }

  Future<Uint8List> _loadMap(TileId t) async {
    final bytes = await _get(mapUri(t));
    // Normally unpacked by the HTTP client already.
    return bytes.length > 2 && bytes[0] == 0x1f && bytes[1] == 0x8b
        ? Uint8List.fromList(gzip.decode(bytes))
        : bytes;
  }

  /// Mapterhorn: the laser surveys of many countries as terrain tiles, also
  /// for commercial use and for storing. It has [surveyZoom] only where there
  /// is a national survey; below that it would fall back to satellite data
  /// that includes trees and houses.
  static Uri surveyUri(TileId t) =>
      Uri.parse('https://tiles.mapterhorn.com/${t.z}/${t.x}/${t.y}.webp');
  static const surveyZoom = 13;
  static const surveyTileSize = 512;

  Future<Float32List?> terrain(TileId t) =>
      _heights(terrainUri(t), ElevationGrid.tileSize);

  /// Heights of the bare ground, null where there is no survey.
  Future<Float32List?> survey(TileId t) =>
      _heights(surveyUri(t), surveyTileSize);

  Future<Float32List?> _heights(Uri uri, int size) async {
    final bytes = await _get(uri);
    if (bytes.isEmpty) return null;
    final codec = await ui.instantiateImageCodec(bytes);
    try {
      final image = (await codec.getNextFrame()).image;
      try {
        final data = await image.toByteData();
        if (image.width != size || image.height != size || data == null) {
          throw const FormatException('Höhenkachel defekt');
        }
        return terrariumElevations(Uint8List.sublistView(data));
      } finally {
        image.dispose();
      }
    } finally {
      codec.dispose();
    }
  }

  Future<Uint8List> _get(Uri uri) async {
    final r = await _http.get(uri, headers: _headers).timeout(timeout);
    return switch (r.statusCode) {
      200 => r.bodyBytes,
      204 || 404 => Uint8List(0),
      final code => throw HttpException('Antwort $code', uri: uri),
    };
  }
}

enum EnvironmentStatus {
  /// Nothing to do yet, or the route has no GPS track.
  idle,
  loading,

  /// No connection; tries again after a while.
  waiting,
  complete,

  /// The limit for one download is reached; the next ride goes on.
  stopped,
}

/// Makes the environment of a route while it is ridden: first what is
/// stored, then section by section what lies ahead, then the rest. Each
/// finished section is stored, so after one ride with a connection the route
/// needs none any more.
class EnvironmentLoader extends ChangeNotifier {
  EnvironmentLoader({
    required this.route,
    required this.store,
    required this.source,
    this.retry = const [
      Duration(seconds: 15),
      Duration(minutes: 1),
      Duration(minutes: 5),
    ],
  }) : environment = RouteEnvironment(route);

  final RouteProfile route;
  final RouteStore store;

  /// Null shows only what is stored.
  final EnvironmentSource? source;

  /// Pauses after failed attempts; the last one repeats.
  final List<Duration> retry;
  final RouteEnvironment environment;

  EnvironmentStatus get status => _status;
  EnvironmentStatus _status = EnvironmentStatus.idle;

  bool _disposed = false;
  Timer? _pause;
  Completer<void>? _pausing;
  final Map<TileId, Uint8List> _map = {};
  final Map<TileId, Float32List?> _terrain = {};
  int _mapTiles = 0, _mapBytes = 0;

  void _set(EnvironmentStatus s) {
    if (_disposed || s == _status) return;
    _status = s;
    notifyListeners();
  }

  /// Reads what is stored. [run] does this too.
  Future<void> loadStored() async {
    final lines = await store.readEnvironment(route.id);
    if (lines.isEmpty || _disposed) return;
    final step = route.stepM;
    final sections = await Isolate.run(
      () => [for (final l in lines) ?EnvironmentSection.decode(l, step)],
    );
    if (_disposed) return;
    environment.add(sections);
    if (environment.complete) _set(EnvironmentStatus.complete);
  }

  /// Loads until everything is there. [position] is asked before every
  /// section, so what the rider sees next comes first.
  Future<void> run(double Function() position) async {
    await loadStored();
    final track = route.track, source = this.source;
    if (track == null || source == null) return;
    var failures = 0;
    while (!_disposed && !environment.complete) {
      _set(EnvironmentStatus.loading);
      try {
        final section = await _make(source, track, _next(position()));
        if (_disposed) return;
        environment.add([section]);
        failures = 0;
        await store.addEnvironment(route.id, section.encode(route.stepM));
      } on _LimitReached {
        _set(EnvironmentStatus.stopped);
        break;
      } on Object catch (e) {
        if (_disposed) return;
        debugPrint('Umgebung laden fehlgeschlagen: $e');
        _set(EnvironmentStatus.waiting);
        await _wait(retry[math.min(failures++, retry.length - 1)]);
      }
    }
    _map.clear();
    _terrain.clear();
    if (environment.complete) _set(EnvironmentStatus.complete);
  }

  int _next(double position) {
    final here = environment.indexAt(position), n = environment.sectionCount;
    for (var k = 0; k < n; k++) {
      final i = (here + k) % n;
      if (environment[i] == null) return i;
    }
    return here;
  }

  Future<EnvironmentSection> _make(
    EnvironmentSource source,
    RouteTrack track,
    int index,
  ) async {
    final need = tilesForSection(track, index);
    final terrain = {...need.ground, ...need.near, ...need.far};
    // Neighbouring sections share most tiles; older ones can go.
    _map.removeWhere((id, _) => !need.map.contains(id));
    _terrain.removeWhere((id, _) => !terrain.contains(id));
    await _inParallel([
      for (final id in need.map)
        if (!_map.containsKey(id))
          () async {
            if (_mapTiles >= EnvironmentSource.maxMapTiles ||
                _mapBytes >= EnvironmentSource.maxMapBytes) {
              throw const _LimitReached();
            }
            _mapTiles++;
            final bytes = await source.map(id);
            _mapBytes += bytes.length;
            _map[id] = bytes;
          },
    ]);
    await _inParallel([
      for (final id in terrain)
        if (!_terrain.containsKey(id))
          () async => _terrain[id] = await source.terrain(id),
    ]);
    ElevationGrid grid(int zoom, Set<TileId> ids) =>
        ElevationGrid(zoom, {for (final id in ids) id: ?_terrain[id]});
    return _build(
      track: track,
      stepM: route.stepM,
      index: index,
      map: {for (final id in need.map) id: _map[id]!},
      ground: grid(groundZoom, need.ground),
      near: grid(nearHillZoom, need.near),
      far: grid(farHillZoom, need.far),
    );
  }

  /// Static, so the isolate gets only the data and not the whole loader.
  static Future<EnvironmentSection> _build({
    required RouteTrack track,
    required double stepM,
    required int index,
    required Map<TileId, Uint8List> map,
    required ElevationGrid ground,
    required ElevationGrid near,
    required ElevationGrid far,
  }) => Isolate.run(
    () => buildSection(
      track: track,
      stepM: stepM,
      index: index,
      map: map,
      ground: ground,
      nearHills: near,
      farHills: far,
    ),
  );

  Future<void> _inParallel(List<Future<void> Function()> jobs) async {
    var next = 0;
    Future<void> worker() async {
      while (next < jobs.length && !_disposed) {
        await jobs[next++]();
      }
    }

    await Future.wait([
      for (var i = 0; i < EnvironmentSource.parallel; i++) worker(),
    ]);
  }

  Future<void> _wait(Duration d) {
    final done = _pausing = Completer<void>();
    _pause = Timer(d, done.complete);
    return done.future;
  }

  @override
  void dispose() {
    _disposed = true;
    _pause?.cancel();
    if (_pausing case final p? when !p.isCompleted) p.complete();
    environment.dispose();
    super.dispose();
  }
}

class _LimitReached implements Exception {
  const _LimitReached();
}
