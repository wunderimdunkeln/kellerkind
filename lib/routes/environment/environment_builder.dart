/// Turns map tiles and terrain into an [EnvironmentSection]. Pure
/// calculation without network or Flutter, so it runs in its own isolate.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import '../route_plan.dart';
import '../route_profile.dart';
import 'elevation_grid.dart';
import 'route_environment.dart';
import 'vector_tile.dart';

/// Zoom levels of the sources: map data, names of cities, the ground beside the road, hills
/// up to 5 km away and the mountains beyond.
const mapZoom = 14;
const placeZoom = 10;
const groundZoom = 12;
const nearHillZoom = 10;
const farHillZoom = 9;

const _nearHillsFromM = 900.0;
const _farHillsFromM = 5000.0;
const _farHillsToM = 30000.0;

/// The tiles section [index] of a route needs.
({Set<TileId> map, Set<TileId> ground, Set<TileId> near, Set<TileId> far})
tilesForSection(RouteTrack track, int index) {
  final (first, last) = _range(track.length, index);
  Set<TileId> around(int z, double radius, int every) {
    final out = <TileId>{};
    for (var i = first; i < last; i += every) {
      final lat = track.lat[i], lng = track.lng[i];
      final dLat = radius / _metresPerDegree;
      final dLng = dLat / math.cos(lat * math.pi / 180);
      final a = tilePosition(lat + dLat, lng - dLng, z);
      final b = tilePosition(lat - dLat, lng + dLng, z);
      for (var x = a.x.floor(); x <= b.x.floor(); x++) {
        for (var y = a.y.floor(); y <= b.y.floor(); y++) {
          out.add((z: z, x: x % (1 << z), y: y));
        }
      }
    }
    return out;
  }

  const views = EnvironmentSection.pointsPerSkyline;
  return (
    // Places are also in the tiles next to their own, so cities close by are
    // never missed.
    map: {...around(mapZoom, 410, 5), ...around(placeZoom, 0, views)},
    ground: around(groundZoom, 550, 5),
    near: around(nearHillZoom, _farHillsFromM, views),
    far: around(farHillZoom, _farHillsToM, views),
  );
}

(int, int) _range(int points, int index) {
  const n = EnvironmentSection.pointsPerSection;
  return (index * n, math.min(points, (index + 1) * n));
}

const _metresPerDegree = 111320.0;

EnvironmentSection buildSection({
  required RouteTrack track,
  required double stepM,
  required int index,
  required Map<TileId, Uint8List> map,
  required ElevationGrid ground,
  required ElevationGrid nearHills,
  required ElevationGrid farHills,
}) => _Builder(track, stepM, index, ground, nearHills, farHills).build(map);

class _Area {
  _Area(this.land, this.rings) {
    for (final r in rings) {
      for (var i = 0; i < r.length; i += 2) {
        left = math.min(left, r[i]);
        right = math.max(right, r[i]);
        bottom = math.min(bottom, r[i + 1]);
        top = math.max(top, r[i + 1]);
      }
    }
  }

  final Land land;
  final List<Float64List> rings;
  double left = double.infinity, right = double.negativeInfinity;
  double bottom = double.infinity, top = double.negativeInfinity;

  bool contains(double x, double y) {
    if (x < left || x > right || y < bottom || y > top) return false;
    var inside = false;
    for (final r in rings) {
      for (var i = 0, j = r.length - 2; i < r.length; j = i, i += 2) {
        final yi = r[i + 1], yj = r[j + 1];
        if ((yi > y) != (yj > y) &&
            x < (r[j] - r[i]) * (y - yi) / (yj - yi) + r[i]) {
          inside = !inside;
        }
      }
    }
    return inside;
  }
}

class _Builder {
  _Builder(
    this.track,
    this.stepM,
    this.index,
    this.ground,
    this.nearHills,
    this.farHills,
  ) {
    final (a, b) = _range(track.length, index);
    first = a;
    last = b;
    // A bit of road before and after, so what lies near the ends of the
    // section is measured from the right piece of road.
    from = math.max(0, first - 10);
    final to = math.min(track.length, last + 10);
    _lat0 = track.lat[first];
    _lng0 = track.lng[first];
    _metresPerLng = _metresPerDegree * math.cos(_lat0 * math.pi / 180);
    x = Float64List(to - from);
    y = Float64List(to - from);
    for (var i = 0; i < x.length; i++) {
      x[i] = _x(track.lng[from + i]);
      y[i] = _y(track.lat[from + i]);
    }
    plan = RoutePlan(y, x, stepM, startM: from * stepM);
    _left = x.reduce(math.min) - _nearM;
    _right = x.reduce(math.max) + _nearM;
    _bottom = y.reduce(math.min) - _nearM;
    _top = y.reduce(math.max) + _nearM;
  }

  /// Roads and buildings further away than this are left out.
  static const _nearM = 200.0;
  static const _buildingsM = 120.0;

  final RouteTrack track;
  final double stepM;
  final int index;
  final ElevationGrid ground, nearHills, farHills;

  late final int first, last, from;

  /// The road in metres east and north of the start of the section.
  late final Float64List x, y;

  /// The same as the curve that is drawn. What is measured from it comes back
  /// to its real place.
  late final RoutePlan plan;
  late final double _lat0, _lng0, _metresPerLng;
  late final double _left, _right, _bottom, _top;

  double _x(double lng) => (lng - _lng0) * _metresPerLng;
  double _y(double lat) => (lat - _lat0) * _metresPerDegree;

  static const _layers = {
    'water',
    'waterway',
    'landcover',
    'landuse',
    'building',
    'transportation',
  };

  EnvironmentSection build(Map<TileId, Uint8List> map) {
    final areas = <_Area>[];
    final lines = <EnvironmentLine>[];
    final buildings = <EnvironmentBuilding>[];
    final cities = <_City>[];
    final roads = <_Road>[];
    for (final MapEntry(key: id, value: bytes) in map.entries) {
      if (bytes.isEmpty) continue;
      if (id.z == placeZoom) {
        cities.addAll(_cities(id, bytes));
        continue;
      }
      final layers = readVectorTile(bytes, layers: _layers);
      layers.forEach((layer, features) {
        for (final f in features) {
          if (f.type == TileGeometry.polygon) {
            if (layer == 'building') {
              for (final ring in f.parts) {
                final b = _building(id, ring, f.tags['render_height']);
                if (b != null) buildings.add(b);
              }
            } else if (_landOf(layer, f) case final land?) {
              areas.add(_Area(land, [for (final r in f.parts) _local(id, r)]));
            }
          } else if (f.type == TileGeometry.line) {
            if (layer == 'transportation') {
              if (_roadOf(f) case (final half, final unlikely)?) {
                for (final part in f.parts) {
                  _addRoad(roads, _local(id, part), half, unlikely);
                }
              }
            }
            if (_lineOf(layer, f) case final kind?) {
              for (final part in f.parts) {
                _addLine(lines, kind, _local(id, part));
              }
            }
          }
        }
      });
    }
    // What counts most is asked first.
    areas.sort((a, b) => _priority(b.land) - _priority(a.land));

    const strips = EnvironmentSection.strips;
    final n = last - first;
    final land = Uint8List(n * 2 * strips.length);
    final rise = Float32List(land.length);
    final overWater = Uint8List(n);
    final water = [
      for (final a in areas)
        if (a.land == Land.water) a,
    ];
    for (var p = 0; p < n; p++) {
      final at = (first + p) * stepM;
      final (roadY, roadX) = plan.roadAt(at);
      final (north, east) = plan.forwardAt(at);
      if (water.any((a) => a.contains(roadX, roadY))) overWater[p] = 1;
      final road = _groundAt(roadX, roadY);
      for (final side in const [-1, 1]) {
        var inner = EnvironmentSection.verge;
        for (var s = 0; s < strips.length; s++) {
          final slot = EnvironmentSection.slot(p, side, s);
          final mid = side * (inner + strips[s]) / 2;
          land[slot] = _landAt(areas, roadX + north * mid, roadY - east * mid);
          final edge = side * strips[s];
          rise[slot] =
              _groundAt(roadX + north * edge, roadY - east * edge) - road;
          inner = strips[s];
        }
      }
    }
    final (nearSky, farSky) = _skylines();
    return EnvironmentSection(
      index: index,
      points: n,
      land: land,
      rise: rise,
      overWater: overWater,
      roadHalf: _roadWidths(roads),
      lines: lines,
      buildings: _markCity(_thinOut(buildings), cities),
      nearSkyline: nearSky,
      farSkyline: farSky,
    );
  }

  Float64List _local(TileId id, Float64List part) {
    final out = Float64List(part.length);
    for (var i = 0; i < part.length; i += 2) {
      final p = tileLatLng(id.x + part[i], id.y + part[i + 1], id.z);
      out[i] = _x(p.lng);
      out[i + 1] = _y(p.lat);
    }
    return out;
  }

  // ---- Land and terrain ----

  /// Null for areas that say nothing about how it looks there.
  static Land? _landOf(String layer, TileFeature f) =>
      switch ((layer, f.text('class'))) {
        ('water', _) => f.text('brunnel') == 'tunnel' ? null : Land.water,
        ('landcover', 'wood') => Land.forest,
        ('landcover', 'farmland') => Land.field,
        ('landcover', 'grass') => Land.meadow,
        ('landcover', 'rock') => Land.rock,
        ('landcover', 'ice') => Land.ice,
        ('landcover', 'sand') => Land.sand,
        ('landcover', 'wetland') => Land.wetland,
        (
          'landuse',
          'residential' ||
              'suburb' ||
              'quarter' ||
              'neighbourhood' ||
              'school' ||
              'university' ||
              'kindergarten' ||
              'college' ||
              'hospital',
        ) =>
          Land.settlement,
        (
          'landuse',
          'commercial' ||
              'industrial' ||
              'retail' ||
              'railway' ||
              'garages' ||
              'bus_station',
        ) =>
          Land.industrial,
        ('landuse', 'quarry') => Land.rock,
        _ => null,
      };

  static int _priority(Land l) => switch (l) {
    Land.water => 4,
    Land.forest || Land.rock || Land.ice || Land.sand || Land.wetland => 3,
    Land.settlement || Land.industrial => 2,
    Land.field || Land.meadow => 1,
  };

  static int _landAt(List<_Area> areas, double x, double y) {
    for (final a in areas) {
      if (a.contains(x, y)) return a.land.index;
    }
    return Land.meadow.index;
  }

  double _groundAt(double x, double y) =>
      ground.at(_lat0 + y / _metresPerDegree, _lng0 + x / _metresPerLng);

  /// Unit vector east, north of the road at local point [i], averaged over
  /// a few points so GPS jitter does not swing the land around.
  (double, double) _direction(int i) {
    for (var r = 2; r < x.length; r += 2) {
      final a = math.max(0, i - r), b = math.min(x.length - 1, i + r);
      final dx = x[b] - x[a], dy = y[b] - y[a];
      final length = math.sqrt(dx * dx + dy * dy);
      if (length > 1) return (dx / length, dy / length);
    }
    return (0, 1);
  }

  (Float32List, Float32List) _skylines() {
    const every = EnvironmentSection.pointsPerSkyline;
    const directions = EnvironmentSection.skylineDirections;
    final views = [for (var i = first; i < last; i += every) i];
    final near = Float32List(views.length * directions);
    final far = Float32List(views.length * directions);
    for (final (v, i) in views.indexed) {
      final lat = track.lat[i], lng = track.lng[i];
      final perLng = _metresPerDegree * math.cos(lat * math.pi / 180);
      double highest(ElevationGrid g, double from, double to, double by, a) {
        final eye = g.at(lat, lng) + 2.4;
        final east = math.sin(a) / perLng;
        final north = math.cos(a) / _metresPerDegree;
        var best = -1.0;
        for (var d = from; d <= to; d += by) {
          // The earth curves away; the air bends the view a little back.
          final drop = d * d * 0.87 / (2 * 6371000);
          final h = g.at(lat + north * d, lng + east * d) - drop - eye;
          best = math.max(best, h / d);
        }
        return best;
      }

      for (var k = 0; k < directions; k++) {
        final a = k * 2 * math.pi / directions;
        near[v * directions + k] = highest(
          nearHills,
          _nearHillsFromM,
          _farHillsFromM,
          100,
          a,
        );
        far[v * directions + k] = highest(
          farHills,
          _farHillsFromM,
          _farHillsToM,
          250,
          a,
        );
      }
    }
    return (near, far);
  }

  // ---- Roads, railways, rivers ----

  static LineKind? _lineOf(String layer, TileFeature f) {
    if (f.text('brunnel') == 'tunnel') return null;
    final c = f.text('class');
    if (layer == 'waterway') {
      return switch (c) {
        'river' || 'canal' => LineKind.river,
        'stream' => LineKind.stream,
        _ => null,
      };
    }
    if (layer != 'transportation') return null;
    return switch (c) {
      'motorway' || 'trunk' => LineKind.highway,
      'primary' || 'secondary' => LineKind.mainRoad,
      'tertiary' || 'minor' => LineKind.road,
      // Drives and parking lanes would only be clutter.
      'service' => f.tags.containsKey('service') ? null : LineKind.lane,
      'track' => LineKind.track,
      'path' => f.text('subclass') == 'platform' ? null : LineKind.path,
      'rail' || 'transit' => LineKind.rail,
      _ => null,
    };
  }

  /// Metres along the route and beside it; null if further away than
  /// [_nearM].
  (double, double)? _onRoute(double px, double py) {
    if (px < _left || px > _right || py < _bottom || py > _top) return null;
    var best = _nearM * _nearM;
    (double, double)? found;
    for (var i = 0; i < x.length - 1; i++) {
      final dx = x[i + 1] - x[i], dy = y[i + 1] - y[i];
      final l2 = dx * dx + dy * dy;
      if (l2 < 0.01) continue;
      final ex = px - x[i], ey = py - y[i];
      final along = (ex * dx + ey * dy) / l2;
      final t = along.clamp(0.0, 1.0);
      final ox = ex - t * dx, oy = ey - t * dy;
      final d2 = ox * ox + oy * oy;
      if (d2 < best) {
        best = d2;
        // Before the start and after the end there is no "beside the road".
        final outside =
            i == 0 && along < -0.3 || i == x.length - 2 && along > 1.3;
        found = outside ? null : ((from + i + t) * stepM, 0);
      }
    }
    return found == null ? null : plan.besideAt((py, px), found.$1);
  }

  static const _sampleM = 10.0;

  void _addLine(List<EnvironmentLine> out, LineKind kind, Float64List points) {
    var at = <double>[], lateral = <double>[];
    void finish() {
      if (at.length >= 2) {
        out.add(
          EnvironmentLine(
            kind,
            Float32List.fromList(at),
            Float32List.fromList(lateral),
          ),
        );
      }
      at = [];
      lateral = [];
    }

    // One sample beyond both ends, so sections join without a gap.
    final start = first * stepM - _sampleM, end = last * stepM + _sampleM;
    void add(double px, double py) {
      final p = _onRoute(px, py);
      if (p == null) return finish();
      final (s, l) = p;
      if (s < start || s > end) return finish();
      if (at.isNotEmpty) {
        final ds = (s - at.last).abs(), dl = (l - lateral.last).abs();
        // In a bend the nearest piece of road can jump.
        if (ds > 60) finish();
        // The road being ridden is part of the map too.
        if (at.isNotEmpty && l.abs() < 9 && lateral.last.abs() < 9) {
          if (dl < ds * 0.5) finish();
        }
      }
      // Leave out points on a straight line.
      if (at.length >= 2) {
        final a = at[at.length - 2], la = lateral[at.length - 2];
        final ds = s - a, dl = l - la;
        final length = math.sqrt(ds * ds + dl * dl);
        if (length > 0.1 && length < 40) {
          final off =
              ((at.last - a) * dl - (lateral.last - la) * ds).abs() / length;
          if (off < 0.5) {
            at.removeLast();
            lateral.removeLast();
          }
        }
      }
      at.add(s);
      lateral.add(l);
    }

    for (var i = 0; i + 3 < points.length; i += 2) {
      final x0 = points[i], y0 = points[i + 1];
      final x1 = points[i + 2], y1 = points[i + 3];
      if (math.max(x0, x1) < _left ||
          math.min(x0, x1) > _right ||
          math.max(y0, y1) < _bottom ||
          math.min(y0, y1) > _top) {
        finish();
        continue;
      }
      if (at.isEmpty) add(x0, y0);
      final length = math.sqrt(math.pow(x1 - x0, 2) + math.pow(y1 - y0, 2));
      final steps = math.max(1, (length / _sampleM).ceil());
      for (var k = 1; k <= steps; k++) {
        add(x0 + (x1 - x0) * k / steps, y0 + (y1 - y0) * k / steps);
      }
    }
    finish();
  }

  // ---- The width of the ridden road ----

  /// Half the usual width in metres of a road that can be ridden, and how
  /// many metres closer than others it has to be to count as the ridden one:
  /// the track runs beside the road more often than on the cycle path.
  static (double, double)? _roadOf(TileFeature f) {
    final oneWay = f.tags['oneway'] == 1;
    return switch (f.text('class')) {
      'motorway' || 'trunk' => (4.0, 0),
      'primary' => (3.7, 0),
      'secondary' => (3.3, 0),
      'tertiary' => (2.9, 0),
      'minor' => (oneWay ? 2.0 : 2.4, 0),
      'service' => (1.9, 4),
      'track' => (1.5, 4),
      'path' => f.text('subclass') == 'platform' ? null : (1.4, 6),
      _ => null,
    };
  }

  void _addRoad(
    List<_Road> out,
    Float64List points,
    double half,
    double unlikely,
  ) {
    for (var i = 0; i + 3 < points.length; i += 2) {
      final x0 = points[i], y0 = points[i + 1];
      final dx = points[i + 2] - x0, dy = points[i + 3] - y0;
      final length = math.sqrt(dx * dx + dy * dy);
      if (length < 0.1 ||
          math.max(x0, x0 + dx) < _left ||
          math.min(x0, x0 + dx) > _right ||
          math.max(y0, y0 + dy) < _bottom ||
          math.min(y0, y0 + dy) > _top) {
        continue;
      }
      out.add((
        x: x0,
        y: y0,
        east: dx / length,
        north: dy / length,
        length: length,
        half: half,
        unlikely: unlikely,
      ));
    }
  }

  /// Half the width of the road at every point of the section, in decimetres.
  Uint8List _roadWidths(List<_Road> roads) {
    // Null where no road runs along the track.
    final found = [for (var i = 0; i < x.length; i++) _roadHalfAt(roads, i)];
    // Crossings and short gaps must not make the road jump.
    const calm = 4, soft = 2;
    final steady = [
      for (var i = 0; i < found.length; i++)
        () {
          final around = [
            for (
              var k = math.max(0, i - calm);
              k <= math.min(found.length - 1, i + calm);
              k++
            )
              ?found[k],
          ]..sort();
          return around.isEmpty
              ? EnvironmentSection.usualRoadHalf
              : around[around.length ~/ 2];
        }(),
    ];
    final out = Uint8List(last - first);
    for (var p = 0; p < out.length; p++) {
      final i = first - from + p;
      final a = math.max(0, i - soft);
      final b = math.min(steady.length, i + soft + 1);
      final sum = steady.sublist(a, b).reduce((v, w) => v + w);
      out[p] = (sum / (b - a) * 10).round();
    }
    return out;
  }

  double? _roadHalfAt(List<_Road> roads, int i) {
    // GPS and map differ by a few metres.
    const reach = 18.0, turned = 25.0;
    final (east, north) = _direction(i);
    var best = reach;
    double? half;
    for (final r in roads) {
      final ex = x[i] - r.x, ey = y[i] - r.y;
      final along = (ex * r.east + ey * r.north).clamp(0.0, r.length);
      final ox = ex - along * r.east, oy = ey - along * r.north;
      final off =
          math.sqrt(ox * ox + oy * oy) +
          turned * (east * r.north - north * r.east).abs() +
          r.unlikely;
      if (off < best) {
        best = off;
        half = r.half;
      }
    }
    return half;
  }

  // ---- Buildings ----

  EnvironmentBuilding? _building(TileId id, Float64List ring, Object? height) {
    final n = ring.length ~/ 2;
    if (n < 3) return null;
    // Rings that run the other way are courtyards.
    var turning = 0.0;
    for (var i = 0, j = n - 1; i < n; j = i++) {
      turning += ring[j * 2] * ring[i * 2 + 1] - ring[i * 2] * ring[j * 2 + 1];
    }
    if (turning <= 0) return null;
    // Tiles overlap a little; a building belongs to the one of its middle.
    double middle(int axis) {
      var low = double.infinity, high = double.negativeInfinity;
      for (var i = axis; i < ring.length; i += 2) {
        low = math.min(low, ring[i]);
        high = math.max(high, ring[i]);
      }
      return (low + high) / 2;
    }

    if (middle(0).floor() != 0 || middle(1).floor() != 0) return null;
    final r = _local(id, ring);
    if (r[0] < _left || r[0] > _right || r[1] < _bottom || r[1] > _top) {
      return null;
    }
    // A box along the longest wall.
    var longest = 0.0, ux = 1.0, uy = 0.0, area = 0.0;
    for (var i = 0, j = n - 1; i < n; j = i++) {
      final dx = r[i * 2] - r[j * 2], dy = r[i * 2 + 1] - r[j * 2 + 1];
      final length = math.sqrt(dx * dx + dy * dy);
      if (length > longest) {
        longest = length;
        ux = dx / length;
        uy = dy / length;
      }
      area += (r[j * 2] * r[i * 2 + 1] - r[i * 2] * r[j * 2 + 1]) / 2;
    }
    var u0 = double.infinity, u1 = double.negativeInfinity;
    var v0 = double.infinity, v1 = double.negativeInfinity;
    for (var i = 0; i < n; i++) {
      final u = r[i * 2] * ux + r[i * 2 + 1] * uy;
      final v = r[i * 2] * uy - r[i * 2 + 1] * ux;
      u0 = math.min(u0, u);
      u1 = math.max(u1, u);
      v0 = math.min(v0, v);
      v1 = math.max(v1, v);
    }
    var halfLength = (u1 - u0) / 2, halfWidth = (v1 - v0) / 2;
    if (area.abs() < 25 || halfWidth < 1) return null;
    // Angled houses fill only part of their box.
    final fill = math.sqrt(area.abs() / (4 * halfLength * halfWidth));
    halfLength *= fill;
    halfWidth *= fill;
    final u = (u0 + u1) / 2, v = (v0 + v1) / 2;
    final p = _onRoute(u * ux + v * uy, u * uy - v * ux);
    if (p == null) return null;
    final point = (p.$1 / stepM).floor();
    if (point < first || point >= last) return null;
    final (north, east) = plan.forwardAt(p.$1);
    var angle = math.atan2(ux, uy) - math.atan2(east, north);
    if (halfWidth > halfLength) {
      (halfLength, halfWidth) = (halfWidth, halfLength);
      angle += math.pi / 2;
    }
    angle = (angle + math.pi / 2) % math.pi - math.pi / 2;

    // Keep the road clear: GPS and map differ by a few metres.
    var lateral = p.$2;
    final reach =
        (halfLength * math.sin(angle)).abs() +
        (halfWidth * math.cos(angle)).abs();
    const clear = 5.5;
    final missing = clear - (lateral.abs() - reach);
    if (missing > 5 || lateral.abs() - reach > _buildingsM) return null;
    if (missing > 0) lateral += lateral.sign * missing;
    return EnvironmentBuilding(
      at: p.$1,
      lateral: lateral,
      halfLength: halfLength,
      halfWidth: halfWidth,
      height: switch (height) {
        final num h when h > 0 => h.clamp(2.5, 150).toDouble(),
        _ => 6,
      },
      angle: angle,
    );
  }

  /// In towns only the front rows can be seen anyway.
  static const _perBlock = 9;
  static const _blockM = 60.0;

  static List<EnvironmentBuilding> _thinOut(List<EnvironmentBuilding> all) {
    all.sort((a, b) => a.lateral.abs().compareTo(b.lateral.abs()));
    final count = <(int, bool), int>{};
    final kept = [
      for (final b in all)
        if (count.update(
              (b.at ~/ _blockM, b.lateral < 0),
              (n) => n + 1,
              ifAbsent: () => 1,
            ) <=
            _perBlock)
          b,
    ];
    return kept..sort((a, b) => a.at.compareTo(b.at));
  }

  // ---- Cities ----

  /// Large cities, in metres from the start of the section.
  Iterable<_City> _cities(TileId id, Uint8List bytes) sync* {
    final places = readVectorTile(bytes, layers: const {'place'})['place'];
    for (final f in places ?? const <TileFeature>[]) {
      if (f.type != TileGeometry.point || f.text('class') != 'city') continue;
      final at = _local(id, f.parts.first);
      // Rank 1 is a capital like Paris; about 7 is a city like Göttingen.
      final large = switch (f.tags['rank']) {
        final num rank => rank <= 4,
        _ => false,
      };
      yield (x: at[0], y: at[1], reach: large ? 9000 : 4000);
    }
  }

  /// Marks the buildings close to the middle of a city, where houses stand
  /// close together. Its villages and garden suburbs are left out.
  List<EnvironmentBuilding> _markCity(
    List<EnvironmentBuilding> all,
    List<_City> cities,
  ) {
    if (cities.isEmpty) return all;
    const around = 150.0, beside = 60.0, builtUp = 0.14;
    final start = first * stepM, end = last * stepM;
    return [
      for (final b in all)
        () {
          final i = (b.at / stepM).floor().clamp(first, last - 1) - from;
          if (!cities.any((c) {
            final dx = c.x - x[i], dy = c.y - y[i];
            return dx * dx + dy * dy < c.reach * c.reach;
          })) {
            return b;
          }
          // Before or after the house: next to a park it is still a city.
          for (final way in const [-1, 1]) {
            var covered = 0.0;
            for (final o in all) {
              final along = (o.at - b.at) * way;
              if (along >= 0 && along < around && o.lateral.abs() < beside) {
                covered += 4 * o.halfLength * o.halfWidth;
              }
            }
            final length = math.min(
              around,
              way < 0 ? b.at - start : end - b.at,
            );
            if (covered > builtUp * math.max(length, 75) * 2 * beside) {
              return b.inCity();
            }
          }
          return b;
        }(),
    ];
  }
}

/// A straight piece of road: where it starts, its direction and its width.
typedef _Road = ({
  double x,
  double y,
  double east,
  double north,
  double length,
  double half,
  double unlikely,
});

typedef _City = ({double x, double y, double reach});
