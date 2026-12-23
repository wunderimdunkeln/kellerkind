import 'dart:convert';
import 'dart:io';

import 'route_profile.dart';
import 'strava_routes.dart';

/// A route kept on this computer.
class StoredRoute {
  const StoredRoute(this.summary, this.profile, this.loadedAt);
  final RouteSummary summary;
  final RouteProfile profile;
  final DateTime loadedAt;
}

/// The last opened routes, one small file each, so opening one again needs
/// no download.
///
/// Strava's API policy (6.2) allows keeping its data for seven days. Older
/// files are deleted and the route is simply loaded again when needed.
///
/// Next to a route lies its environment (`<id>.env`): what stands along the
/// road, one line per section, added while riding. It goes with the route.
class RouteStore {
  RouteStore(this.dir, {DateTime Function()? clock})
    : _now = clock ?? DateTime.now;

  /// Null keeps nothing (tests).
  final Directory? dir;
  final DateTime Function() _now;

  static const maxAge = Duration(days: 7);
  static const maxRoutes = 20;

  /// Version 2 has the GPS track. Older files are loaded again from Strava.
  static const _version = 2;

  File _file(String id) => File('${dir!.path}/$id.json');
  File _environmentFile(String id) => File('${dir!.path}/$id.env');

  /// All stored routes, newest first. Also removes what is too old,
  /// unreadable or beyond [maxRoutes].
  Future<List<StoredRoute>> load() async {
    final d = dir;
    if (d == null || !await d.exists()) return const [];
    final found = <StoredRoute>[];
    final environments = <File>[];
    await for (final f in d.list()) {
      if (f is! File) continue;
      if (f.path.endsWith('.env')) environments.add(f);
      if (!f.path.endsWith('.json')) continue;
      final r = await _read(f);
      if (r == null) {
        await _delete(f);
      } else {
        found.add(r);
      }
    }
    found.sort((a, b) => b.loadedAt.compareTo(a.loadedAt));
    for (final r in found.skip(maxRoutes)) {
      await _delete(_file(r.summary.id));
    }
    final kept = found.take(maxRoutes).toList();
    final ids = {for (final r in kept) r.summary.id};
    for (final f in environments) {
      final name = f.uri.pathSegments.last;
      if (!ids.contains(name.substring(0, name.length - 4))) await _delete(f);
    }
    return kept;
  }

  Future<StoredRoute?> find(String id) async =>
      dir == null ? null : _read(_file(id));

  /// Null if missing, broken, in an old format or older than [maxAge].
  Future<StoredRoute?> _read(File f) async {
    try {
      final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      if (j['version'] != _version) return null;
      final summary = RouteSummary.fromJson(
        j['summary'] as Map<String, dynamic>,
      );
      final at = DateTime.fromMillisecondsSinceEpoch(j['loadedAt'] as int);
      if (_now().difference(at) >= maxAge) return null;
      return StoredRoute(
        summary,
        RouteProfile.fromJson(j['profile'] as Map<String, dynamic>),
        at,
      );
    } on Object {
      return null;
    }
  }

  /// Stores a route. An environment made for it before is dropped, as it is
  /// measured from the old track, unless [sameTrack].
  ///
  /// [loadedAt] is when its data came from Strava, if not just now.
  Future<void> save(
    RouteSummary summary,
    RouteProfile profile, {
    DateTime? loadedAt,
    bool sameTrack = false,
  }) async {
    final d = dir;
    if (d == null) return;
    await d.create(recursive: true);
    if (!sameTrack) await _delete(_environmentFile(summary.id));
    await _file(summary.id).writeAsString(
      jsonEncode({
        'version': _version,
        'loadedAt': (loadedAt ?? _now()).millisecondsSinceEpoch,
        'summary': summary.toJson(),
        'profile': profile.toJson(),
      }),
      flush: true,
    );
  }

  /// Forgets every route, e.g. once Strava is disconnected.
  Future<void> clear() async {
    final d = dir;
    if (d == null || !await d.exists()) return;
    await for (final f in d.list()) {
      if (f is File && (f.path.endsWith('.json') || f.path.endsWith('.env'))) {
        await _delete(f);
      }
    }
  }

  /// The stored sections of the environment of route [id], one per line.
  Future<List<String>> readEnvironment(String id) async {
    if (dir == null) return const [];
    try {
      return await _environmentFile(id).readAsLines();
    } on FileSystemException {
      return const [];
    }
  }

  /// Adds a section. Appending keeps the file intact when the app is closed
  /// in the middle: only the last line can be broken, and it is loaded again.
  /// Does nothing if the route itself is not stored (any more).
  Future<void> addEnvironment(String id, String line) async {
    if (dir == null || !await _file(id).exists()) return;
    // The line break comes first, so it also ends a line left half written.
    await _environmentFile(id)
        .writeAsString('\n$line', mode: FileMode.append, flush: true);
  }

  static Future<void> _delete(File f) async {
    try {
      if (await f.exists()) await f.delete();
    } on FileSystemException {
      // Already gone or in use; the next load tries again.
    }
  }
}
