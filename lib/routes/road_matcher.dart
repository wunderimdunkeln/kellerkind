/// Moves a recorded track onto the roads and paths of the map, so GPS errors
/// do not end up as bends in the road.
///
/// Every point may lie on any road nearby or on none. Of all the ways through
/// these choices the most likely one wins (a hidden Markov model, solved with
/// the Viterbi algorithm): close to the track, in its direction, and with as
/// many metres along the roads as between the points. So the track does not
/// jump to a parallel road or into a side street. Where the map knows no
/// fitting road, the recorded track stays.
///
/// Pure calculation without network or Flutter, so it runs in its own isolate.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'environment/elevation_grid.dart';
import 'environment/vector_tile.dart';
import 'route_profile.dart';

/// Zoom level of the map tiles; the most detailed there is.
const matchZoom = 14;

/// The map tiles needed to match [track].
Set<TileId> tilesForMatching(RouteTrack track) {
  final out = <TileId>{};
  for (var i = 0; i < track.length; i++) {
    final dLat = _Matcher.reachM / _metresPerDegree;
    final dLng = dLat / math.cos(track.lat[i] * math.pi / 180);
    final a = tilePosition(track.lat[i] + dLat, track.lng[i] - dLng, matchZoom);
    final b = tilePosition(track.lat[i] - dLat, track.lng[i] + dLng, matchZoom);
    for (var x = a.x.floor(); x <= b.x.floor(); x++) {
      for (var y = a.y.floor(); y <= b.y.floor(); y++) {
        out.add((z: matchZoom, x: x % (1 << matchZoom), y: y));
      }
    }
  }
  return out;
}

/// What a point of the matched track lies on.
enum Ground {
  /// No road of the map; the point is where it was recorded.
  unknown,
  road,

  /// A bridge or a tunnel: the road is not at the height of the terrain.
  detached,
}

/// A track on the roads of the map, point by point.
class MatchedTrack {
  const MatchedTrack(this.track, this.ground);
  final RouteTrack track;
  final List<Ground> ground;

  /// Share of the points (0 to 1) that are on a road.
  double get onRoads =>
      ground.where((g) => g != Ground.unknown).length / ground.length;
}

/// The same track on the roads of [map].
MatchedTrack matchToRoads(RouteTrack track, Map<TileId, Uint8List> map) =>
    _Matcher(track).match(map);

const _metresPerDegree = 111320.0;

/// A straight piece of road between two nodes.
class _Edge {
  _Edge(this.a, this.b, this.unlikely, this.level);
  final int a, b;

  /// Added cost per point; the track runs on the road more often than on the
  /// cycle path beside it.
  final double unlikely;

  /// Roads on different levels (bridge, tunnel) do not meet.
  final String level;

  bool get detached => level.startsWith('bridge') || level.startsWith('tunnel');
}

/// A place on a road where a point of the track may belong.
class _Candidate {
  _Candidate(this.edge, this.x, this.y, this.fromA, this.toB, this.cost);

  /// -1 is the recorded place, on no road.
  final int edge;
  final double x, y;

  /// Metres to the ends of the edge.
  final double fromA, toB;
  final double cost;
}

class _Matcher {
  _Matcher(this.track) {
    final n = track.length;
    _lat0 = track.lat[n ~/ 2];
    _lng0 = track.lng[n ~/ 2];
    _metresPerLng = _metresPerDegree * math.cos(_lat0 * math.pi / 180);
    x = Float64List(n);
    y = Float64List(n);
    for (var i = 0; i < n; i++) {
      x[i] = _x(track.lng[i]);
      y[i] = _y(track.lat[i]);
    }
  }

  /// Roads further away than this are not considered.
  static const reachM = 30.0;

  /// Usual GPS error in metres.
  static const _sigmaM = 7.0;

  /// Cost of a road at a right angle to the track.
  static const _turned = 3.0;

  /// Metres of difference between the way along the road and along the track
  /// that cost 1.
  static const _detourM = 4.0;

  /// Cost of being on no road, per point, about that of a road 20 m away;
  /// and of leaving or joining the roads.
  static const _offRoad = 4.0, _change = 6.0;

  /// Shorter stretches on a road (in points) are more likely chance.
  static const _minRun = 6;

  /// Over so many points the track gets back from the road to the recording.
  static const _blend = 8;

  static const _cellM = 50.0;

  final RouteTrack track;

  /// The track in metres east and north of its middle.
  late final Float64List x, y;
  late final double _lat0, _lng0, _metresPerLng;

  final _nodeX = <double>[], _nodeY = <double>[];
  var _edges = <_Edge>[];

  /// Edges by node, and by square of the map.
  final _at = <int, List<int>>{};
  final _cells = <(int, int), List<int>>{};

  double _x(double lng) => (lng - _lng0) * _metresPerLng;
  double _y(double lat) => (lat - _lat0) * _metresPerDegree;

  static (int, int) _cell(double x, double y) =>
      ((x / _cellM).floor(), (y / _cellM).floor());

  MatchedTrack match(Map<TileId, Uint8List> map) {
    _readRoads(map);
    final n = x.length;
    final ground = List.filled(n, Ground.unknown);
    if (_edges.isEmpty) return MatchedTrack(track, ground);
    _join();
    final chosen = _choose();
    final outX = Float64List.fromList(x), outY = Float64List.fromList(y);
    for (var i = 0; i < n;) {
      if (chosen[i].edge < 0) {
        i++;
        continue;
      }
      var end = i + 1;
      while (end < n &&
          chosen[end].edge >= 0 &&
          _way(chosen[end - 1], chosen[end], _limit(end)) != null) {
        end++;
      }
      if (end - i >= math.min(_minRun, n)) {
        _place(chosen, i, end, outX, outY);
        for (var k = i; k < end; k++) {
          ground[k] = _edges[chosen[k].edge].detached
              ? Ground.detached
              : Ground.road;
        }
      }
      i = end;
    }
    _blendOut([for (final g in ground) g != Ground.unknown], outX, outY);
    return MatchedTrack(
      RouteTrack(
        Float64List.fromList([
          for (final v in outY) _lat0 + v / _metresPerDegree,
        ]),
        Float64List.fromList([for (final v in outX) _lng0 + v / _metresPerLng]),
      ),
      ground,
    );
  }

  // ---- The roads as a network ----

  /// Null for what nobody rides on. Paths and drives are less likely.
  static double? _unlikely(TileFeature f) => switch (f.text('class')) {
    'primary' || 'secondary' || 'tertiary' || 'minor' => 0,
    'trunk' => 0.3,
    'service' || 'track' => 0.2,
    'path' => switch (f.text('subclass')) {
      'platform' => null,
      'steps' => 2,
      _ => 0.35,
    },
    _ => null,
  };

  void _readRoads(Map<TileId, Uint8List> map) {
    // Only roads in the squares around the track count.
    final near = <(int, int)>{};
    void mark(double px, double py) {
      final (cx, cy) = _cell(px, py);
      for (var dx = -1; dx <= 1; dx++) {
        for (var dy = -1; dy <= 1; dy++) {
          near.add((cx + dx, cy + dy));
        }
      }
    }

    mark(x[0], y[0]);
    for (var i = 1; i < x.length; i++) {
      final steps = math.max(1, (_length(i) / _cellM).ceil());
      for (var k = 1; k <= steps; k++) {
        mark(
          x[i - 1] + (x[i] - x[i - 1]) * k / steps,
          y[i - 1] + (y[i] - y[i - 1]) * k / steps,
        );
      }
    }

    // The coordinates in tiles are whole numbers, so roads that meet share a
    // node, also across the edge of a tile.
    const units = 4096;
    final nodes = <(int, int), int>{};
    final known = <(int, int)>{};
    for (final MapEntry(key: id, value: bytes) in map.entries) {
      if (bytes.isEmpty) continue;
      int node(double px, double py) {
        final key = (
          ((id.x + px) * units).round(),
          ((id.y + py) * units).round(),
        );
        return nodes[key] ??= () {
          final p = tileLatLng(id.x + px, id.y + py, id.z);
          return _addNode(_x(p.lng), _y(p.lat));
        }();
      }

      final layers = readVectorTile(bytes, layers: const {'transportation'});
      for (final f in layers['transportation'] ?? const <TileFeature>[]) {
        if (f.type != TileGeometry.line) continue;
        final unlikely = _unlikely(f);
        if (unlikely == null) continue;
        final level = '${f.text('brunnel') ?? ''}${f.tags['layer'] ?? ''}';
        for (final p in f.parts) {
          for (var i = 0; i + 3 < p.length; i += 2) {
            final a = node(p[i], p[i + 1]), b = node(p[i + 2], p[i + 3]);
            if (a == b || !_touches(near, a, b)) continue;
            if (!known.add(a < b ? (a, b) : (b, a))) continue;
            _edges.add(_Edge(a, b, unlikely, level));
          }
        }
      }
    }
  }

  int _addNode(double px, double py) {
    _nodeX.add(px);
    _nodeY.add(py);
    return _nodeX.length - 1;
  }

  /// The squares of the map an edge runs through; some may come twice.
  Iterable<(int, int)> _cellsOf(int a, int b) sync* {
    final dx = _nodeX[b] - _nodeX[a], dy = _nodeY[b] - _nodeY[a];
    // Fine enough not to miss more than the very corner of a square.
    final steps = (math.sqrt(dx * dx + dy * dy) / (_cellM / 5)).ceil();
    for (var k = 0; k <= steps; k++) {
      final t = steps == 0 ? 0.0 : k / steps;
      yield _cell(_nodeX[a] + dx * t, _nodeY[a] + dy * t);
    }
  }

  bool _touches(Set<(int, int)> near, int a, int b) =>
      _cellsOf(a, b).any(near.contains);

  void _index() {
    _cells.clear();
    _at.clear();
    for (final (i, e) in _edges.indexed) {
      for (final c in _cellsOf(e.a, e.b).toSet()) {
        (_cells[c] ??= []).add(i);
      }
      (_at[e.a] ??= []).add(i);
      (_at[e.b] ??= []).add(i);
    }
  }

  /// Position (0 to 1) on edge [e] next to a point, and the distance to it.
  (double, double) _beside(_Edge e, double px, double py) {
    final ax = _nodeX[e.a], ay = _nodeY[e.a];
    final dx = _nodeX[e.b] - ax, dy = _nodeY[e.b] - ay;
    final t = (((px - ax) * dx + (py - ay) * dy) / (dx * dx + dy * dy)).clamp(
      0.0,
      1.0,
    );
    final ox = px - ax - t * dx, oy = py - ay - t * dy;
    return (t, math.sqrt(ox * ox + oy * oy));
  }

  /// Connects roads that meet between two nodes: the map leaves out points
  /// that make no visible difference, and cuts roads at the edge of a tile.
  void _join() {
    const touchM = 1.5;
    _index();
    final cuts = <int, List<(double, int)>>{};
    void cut(int edge, double t, int node) {
      final e = _edges[edge];
      if (node != e.a && node != e.b) (cuts[edge] ??= []).add((t, node));
    }

    for (final MapEntry(key: node, value: edges) in _at.entries) {
      if (edges.length != 1) continue;
      final px = _nodeX[node], py = _nodeY[node];
      final around = <int>{
        for (final dx in const [-touchM, touchM])
          for (final dy in const [-touchM, touchM])
            ...?_cells[_cell(px + dx, py + dy)],
      };
      for (final i in around) {
        final (t, d) = _beside(_edges[i], px, py);
        if (d < touchM) cut(i, t, node);
      }
    }
    final seen = <(int, int)>{};
    for (final list in _cells.values) {
      for (var k = 0; k < list.length; k++) {
        for (var m = k + 1; m < list.length; m++) {
          final i = list[k], j = list[m];
          final e = _edges[i], f = _edges[j];
          if (e.level != f.level ||
              e.a == f.a ||
              e.a == f.b ||
              e.b == f.a ||
              e.b == f.b ||
              !seen.add((i, j))) {
            continue;
          }
          final ex = _nodeX[e.b] - _nodeX[e.a], ey = _nodeY[e.b] - _nodeY[e.a];
          final fx = _nodeX[f.b] - _nodeX[f.a], fy = _nodeY[f.b] - _nodeY[f.a];
          final cross = ex * fy - ey * fx;
          if (cross.abs() < 1e-6) continue;
          final gx = _nodeX[f.a] - _nodeX[e.a], gy = _nodeY[f.a] - _nodeY[e.a];
          final t = (gx * fy - gy * fx) / cross;
          final u = (gx * ey - gy * ex) / cross;
          if (t <= 0 || t >= 1 || u <= 0 || u >= 1) continue;
          final node = _addNode(_nodeX[e.a] + ex * t, _nodeY[e.a] + ey * t);
          cut(i, t, node);
          cut(j, u, node);
        }
      }
    }
    if (cuts.isEmpty) return;
    final out = <_Edge>[];
    for (final (i, e) in _edges.indexed) {
      final list = cuts[i]?..sort((a, b) => a.$1.compareTo(b.$1));
      var from = e.a;
      for (final (_, node) in [...?list, (1.0, e.b)]) {
        if (node == from) continue;
        out.add(_Edge(from, node, e.unlikely, e.level));
        from = node;
      }
    }
    _edges = out;
    _index();
  }

  double _edgeLength(_Edge e) {
    final dx = _nodeX[e.b] - _nodeX[e.a], dy = _nodeY[e.b] - _nodeY[e.a];
    return math.sqrt(dx * dx + dy * dy);
  }

  // ---- Choosing the roads ----

  /// Metres between point [i] and the one before.
  double _length(int i) {
    final dx = x[i] - x[i - 1], dy = y[i] - y[i - 1];
    return math.sqrt(dx * dx + dy * dy);
  }

  /// A longer way between point [i] and the one before is out of question.
  double _limit(int i) => 2 * _length(i) + 40;

  List<_Candidate> _candidates(int i) {
    final px = x[i], py = y[i];
    final from = math.max(0, i - 1), to = math.min(x.length - 1, i + 1);
    final hx = x[to] - x[from], hy = y[to] - y[from];
    final h = math.sqrt(hx * hx + hy * hy);
    final (x0, y0) = _cell(px - reachM, py - reachM);
    final (x1, y1) = _cell(px + reachM, py + reachM);
    final near = <int, (double, double)>{};
    for (var cx = x0; cx <= x1; cx++) {
      for (var cy = y0; cy <= y1; cy++) {
        for (final k in _cells[(cx, cy)] ?? const <int>[]) {
          final found = _beside(_edges[k], px, py);
          if (found.$2 <= reachM) near[k] = found;
        }
      }
    }
    final out = <_Candidate>[];
    near.forEach((k, found) {
      final (t, d) = found;
      final e = _edges[k];
      // At the end of an edge the road usually goes on, closer to the point.
      if (t == 0 || t == 1) {
        final node = t == 0 ? e.a : e.b;
        final better = _at[node]!.any((o) {
          final other = near[o]?.$2;
          return o != k &&
              other != null &&
              (other < d - 1e-6 || other < d + 1e-6 && o < k);
        });
        if (better) return;
      }
      final length = _edgeLength(e);
      final dx = (_nodeX[e.b] - _nodeX[e.a]) / length;
      final dy = (_nodeY[e.b] - _nodeY[e.a]) / length;
      final turn = h < 1 ? 0.0 : (hx * dy - hy * dx) / h;
      out.add(
        _Candidate(
          k,
          _nodeX[e.a] + dx * t * length,
          _nodeY[e.a] + dy * t * length,
          t * length,
          (1 - t) * length,
          d * d / (2 * _sigmaM * _sigmaM) + _turned * turn * turn + e.unlikely,
        ),
      );
    });
    out.sort((a, b) => a.cost.compareTo(b.cost));
    return [...out.take(10), _Candidate(-1, px, py, 0, 0, _offRoad)];
  }

  List<_Candidate> _choose() {
    final all = [for (var i = 0; i < x.length; i++) _candidates(i)];
    var cost = [for (final c in all.first) c.cost];
    final before = <List<int>>[const []];
    for (var i = 1; i < all.length; i++) {
      final length = _length(i), limit = _limit(i);
      final next = <double>[], from = <int>[];
      for (final to in all[i]) {
        var best = double.infinity, chosen = 0;
        for (final (k, c) in all[i - 1].indexed) {
          final double step;
          if (c.edge < 0 && to.edge < 0) {
            step = 0;
          } else if (c.edge < 0 || to.edge < 0) {
            step = _change;
          } else {
            // Already too expensive without the way between them.
            if (cost[k] >= best) continue;
            final way = _way(c, to, limit);
            if (way == null) continue;
            step = (way.length - length).abs() / _detourM;
          }
          if (cost[k] + step < best) {
            best = cost[k] + step;
            chosen = k;
          }
        }
        next.add(best + to.cost);
        from.add(chosen);
      }
      cost = next;
      before.add(from);
    }
    var k = 0;
    for (var c = 1; c < cost.length; c++) {
      if (cost[c] < cost[k]) k = c;
    }
    final out = List.filled(all.length, all.last[k]);
    for (var i = all.length - 1; i > 0; i--) {
      k = before[i][k];
      out[i - 1] = all[i - 1][k];
    }
    return out;
  }

  /// Distances from a node to those around it, and the node before each.
  final _reached = <int, (double, Map<int, (double, int)>)>{};

  Map<int, (double, int)> _from(int node, double limit) {
    final known = _reached[node];
    if (known != null && known.$1 >= limit) return known.$2;
    final done = <int, (double, int)>{};
    final open = <int, (double, int)>{node: (0, node)};
    while (open.isNotEmpty) {
      var here = -1;
      var d = double.infinity;
      open.forEach((k, v) {
        if (v.$1 < d) (here, d) = (k, v.$1);
      });
      done[here] = open.remove(here)!;
      for (final i in _at[here] ?? const <int>[]) {
        final e = _edges[i];
        final there = e.a == here ? e.b : e.a;
        final total = d + _edgeLength(e);
        if (total > limit || done.containsKey(there)) continue;
        if (total < (open[there]?.$1 ?? double.infinity)) {
          open[there] = (total, here);
        }
      }
    }
    _reached[node] = (limit, done);
    return done;
  }

  /// The shortest way along the roads and the nodes it starts and ends with
  /// (-1: on the same edge); null if it is longer than [limit].
  ({double length, int start, int end})? _way(
    _Candidate a,
    _Candidate b,
    double limit,
  ) {
    if (a.edge == b.edge) {
      return (length: (a.fromA - b.fromA).abs(), start: -1, end: -1);
    }
    final e = _edges[a.edge], f = _edges[b.edge];
    ({double length, int start, int end})? best;
    for (final (start, before) in [(e.a, a.fromA), (e.b, a.toB)]) {
      final reached = _from(start, limit);
      for (final (end, after) in [(f.a, b.fromA), (f.b, b.toB)]) {
        final between = reached[end]?.$1;
        if (between == null) continue;
        final length = before + between + after;
        if (length <= limit && length < (best?.length ?? double.infinity)) {
          best = (length: length, start: start, end: end);
        }
      }
    }
    return best;
  }

  // ---- The new track ----

  /// Puts the points [from] to [to] (exclusive) on the way along their roads.
  void _place(
    List<_Candidate> chosen,
    int from,
    int to,
    Float64List outX,
    Float64List outY,
  ) {
    // The way with every bend, and how far along it each point is.
    final wayX = [chosen[from].x], wayY = [chosen[from].y], at = [0.0];
    void go(double px, double py) {
      final dx = px - wayX.last, dy = py - wayY.last;
      at.add(at.last + math.sqrt(dx * dx + dy * dy));
      wayX.add(px);
      wayY.add(py);
    }

    var along = Float64List(to - from);
    for (var i = from + 1; i < to; i++) {
      final way = _way(chosen[i - 1], chosen[i], _limit(i))!;
      if (way.start >= 0) {
        final reached = _from(way.start, _limit(i));
        final nodes = [way.end];
        while (nodes.last != way.start) {
          nodes.add(reached[nodes.last]!.$2);
        }
        for (final node in nodes.reversed) {
          go(_nodeX[node], _nodeY[node]);
        }
      }
      go(chosen[i].x, chosen[i].y);
      along[i - from] = at.last;
    }
    // GPS errors along the road would let the scenery speed up and slow down.
    const calm = 3;
    along = Float64List.fromList([
      for (var i = 0; i < along.length; i++)
        () {
          final r = math.min(calm, math.min(i, along.length - 1 - i));
          var sum = 0.0;
          for (var k = i - r; k <= i + r; k++) {
            sum += along[k];
          }
          return sum / (2 * r + 1);
        }(),
    ]);
    var j = 0;
    for (final (i, s) in along.indexed) {
      while (j < at.length - 2 && at[j + 1] < s) {
        j++;
      }
      if (at.length == 1) break;
      final span = at[j + 1] - at[j];
      final t = span <= 0 ? 1.0 : ((s - at[j]) / span).clamp(0.0, 1.0);
      outX[from + i] = wayX[j] + (wayX[j + 1] - wayX[j]) * t;
      outY[from + i] = wayY[j] + (wayY[j + 1] - wayY[j]) * t;
    }
  }

  /// Leads the recorded stretches gently to the roads before and after them.
  void _blendOut(List<bool> onRoad, Float64List outX, Float64List outY) {
    final n = onRoad.length;
    for (var i = 0; i < n;) {
      if (onRoad[i]) {
        i++;
        continue;
      }
      var end = i;
      while (end < n && !onRoad[end]) {
        end++;
      }
      final before = i - 1, after = end;
      final gap = after - before;
      for (var k = i; k < end; k++) {
        // Short gaps go straight from one side to the other.
        final reach = before >= 0 && after < n && gap < 2 * _blend
            ? gap
            : _blend;
        void pull(int from) {
          final w = math.max(0.0, 1 - (k - from).abs() / reach);
          outX[k] += (outX[from] - x[from]) * w;
          outY[k] += (outY[from] - y[from]) * w;
        }

        if (before >= 0) pull(before);
        if (after < n) pull(after);
      }
      i = end;
    }
  }
}
