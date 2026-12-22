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
class RouteStore {
  RouteStore(this.dir, {DateTime Function()? clock})
    : _now = clock ?? DateTime.now;

  /// Null keeps nothing (tests).
  final Directory? dir;
  final DateTime Function() _now;

  static const maxAge = Duration(days: 7);
  static const maxRoutes = 20;

  File _file(String id) => File('${dir!.path}/$id.json');

  /// All stored routes, newest first. Also removes what is too old,
  /// unreadable or beyond [maxRoutes].
  Future<List<StoredRoute>> load() async {
    final d = dir;
    if (d == null || !await d.exists()) return const [];
    final found = <(File, StoredRoute)>[];
    await for (final f in d.list()) {
      if (f is! File || !f.path.endsWith('.json')) continue;
      final r = await _read(f);
      if (r == null) {
        await _delete(f);
      } else {
        found.add((f, r));
      }
    }
    found.sort((a, b) => b.$2.loadedAt.compareTo(a.$2.loadedAt));
    for (final (f, _) in found.skip(maxRoutes)) {
      await _delete(f);
    }
    return [for (final (_, r) in found.take(maxRoutes)) r];
  }

  Future<StoredRoute?> find(String id) async =>
      dir == null ? null : _read(_file(id));

  /// Null if missing, broken or older than [maxAge].
  Future<StoredRoute?> _read(File f) async {
    try {
      final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      final at = DateTime.fromMillisecondsSinceEpoch(j['loadedAt'] as int);
      if (_now().difference(at) >= maxAge) return null;
      return StoredRoute(
        RouteSummary.fromJson(j['summary'] as Map<String, dynamic>),
        RouteProfile.fromJson(j['profile'] as Map<String, dynamic>),
        at,
      );
    } on Object {
      return null;
    }
  }

  Future<void> save(RouteSummary summary, RouteProfile profile) async {
    final d = dir;
    if (d == null) return;
    await d.create(recursive: true);
    await _file(summary.id).writeAsString(
      jsonEncode({
        'loadedAt': _now().millisecondsSinceEpoch,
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
      if (f is File && f.path.endsWith('.json')) await _delete(f);
    }
  }

  static Future<void> _delete(File f) async {
    try {
      await f.delete();
    } on FileSystemException {
      // Already gone or in use; the next load tries again.
    }
  }
}
