/// What really stands along a route: land, water, roads, buildings and the
/// mountains on the horizon, reduced to what the drawn road shows.
///
/// Everything is relative to the road, as distance along the route and
/// metres beside it (right is positive), so drawing needs no map projection.
/// The route is cut into sections of [EnvironmentSection.pointsPerSection]
/// points that are made and stored one by one while riding.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../route_profile.dart';

/// The order is part of the stored format: only add at the end.
enum Land {
  meadow,
  field,
  forest,
  settlement,
  industrial,
  water,
  rock,
  ice,
  sand,
  wetland,
}

/// The order is part of the stored format: only add at the end.
enum LineKind {
  highway(5.5, paved: true),
  mainRoad(4, paved: true),
  road(3, paved: true),
  lane(2, paved: true),
  track(1.4),
  path(0.9),
  rail(1.5),
  river(6, water: true),
  stream(1.2, water: true);

  const LineKind(this.halfWidth, {this.paved = false, this.water = false});
  final double halfWidth;
  final bool paved;
  final bool water;
}

/// A road, railway or river near the route.
class EnvironmentLine {
  EnvironmentLine(this.kind, this.at, this.lateral)
    : assert(at.length == lateral.length && at.length >= 2);

  final LineKind kind;

  /// Metres along the whole route, and beside it, point by point.
  final Float32List at;
  final Float32List lateral;

  late final double from = at.reduce(math.min) - kind.halfWidth;
  late final double to = at.reduce(math.max) + kind.halfWidth;
}

/// A building as a box. [angle] is the direction of its long side in radians
/// from the direction of the road, clockwise.
class EnvironmentBuilding {
  const EnvironmentBuilding({
    required this.at,
    required this.lateral,
    required this.halfLength,
    required this.halfWidth,
    required this.height,
    required this.angle,
    this.city = false,
  });

  final double at;
  final double lateral;
  final double halfLength;
  final double halfWidth;
  final double height;
  final double angle;

  /// In the built-up part of a large city, not in a town or village.
  final bool city;

  EnvironmentBuilding inCity() => EnvironmentBuilding(
    at: at,
    lateral: lateral,
    halfLength: halfLength,
    halfWidth: halfWidth,
    height: height,
    angle: angle,
    city: true,
  );
}

/// One stretch of the route with everything around it.
class EnvironmentSection {
  EnvironmentSection({
    required this.index,
    required this.points,
    required this.land,
    required this.rise,
    required this.overWater,
    required this.roadHalf,
    required this.lines,
    required this.buildings,
    required this.nearSkyline,
    required this.farSkyline,
  });

  static const pointsPerSection = 100;

  /// The land on each side is known in strips up to these distances.
  static const strips = <double>[12, 20, 35, 60, 100, 170, 300, 500];

  /// Up to here the ground is level with the road.
  static const verge = 6.0;

  /// Points between two views of the horizon.
  static const pointsPerSkyline = 25;
  static const skylineDirections = 120;

  final int index;

  /// Number of route points in this section.
  final int points;

  /// [Land] indices: by point, side (left first) and strip.
  final Uint8List land;

  /// Height of the ground above the road in metres at the outer edge of
  /// each strip, in the same order.
  final Float32List rise;

  /// Per point: 1 where the road crosses water.
  final Uint8List overWater;

  /// Per point: half the width of the ridden road in decimetres.
  final Uint8List roadHalf;

  /// For half the width where the map does not know the road, in metres.
  static const usualRoadHalf = 3.0;
  final List<EnvironmentLine> lines;
  final List<EnvironmentBuilding> buildings;

  /// Height of the hills as rise per metre of distance, by view and compass
  /// direction (clockwise from north): up to 5 km away, and beyond.
  final Float32List nearSkyline;
  final Float32List farSkyline;

  int get skylines => nearSkyline.length ~/ skylineDirections;

  static int slot(int point, int side, int strip) =>
      (point * 2 + (side < 0 ? 0 : 1)) * strips.length + strip;

  // ---- Stored form: 16 bit numbers, compressed, as one line of text ----

  static const _version = 4;
  static const _alongUnit = 0.25;
  static const _unit = 0.1;
  static const _skyUnit = 1e-4;
  static const _angleUnit = 0.01;

  String encode(double stepM) {
    final start = index * pointsPerSection * stepM;
    final out = <int>[];
    void put(double v, double unit) =>
        out.add((v / unit).round().clamp(-32768, 32767));
    out.addAll([_version, index, points, skylines]);
    out.addAll(land);
    for (final v in rise) {
      put(v, _unit);
    }
    out.addAll(overWater);
    out.addAll(roadHalf);
    for (final v in nearSkyline.followedBy(farSkyline)) {
      put(v, _skyUnit);
    }
    out.add(lines.length);
    for (final l in lines) {
      out.addAll([l.kind.index, l.at.length]);
      for (var i = 0; i < l.at.length; i++) {
        put(l.at[i] - start, _alongUnit);
        put(l.lateral[i], _unit);
      }
    }
    out.add(buildings.length);
    for (final b in buildings) {
      put(b.at - start, _alongUnit);
      put(b.lateral, _unit);
      put(b.halfLength, _unit);
      put(b.halfWidth, _unit);
      put(b.height, _unit);
      put(b.angle, _angleUnit);
      out.add(b.city ? 1 : 0);
    }
    final data = ByteData(out.length * 2);
    for (final (i, v) in out.indexed) {
      data.setInt16(i * 2, v, Endian.little);
    }
    return base64Encode(gzip.encode(data.buffer.asUint8List()));
  }

  /// Null if [line] is damaged or from another version.
  static EnvironmentSection? decode(String line, double stepM) {
    try {
      final data = ByteData.sublistView(
        Uint8List.fromList(gzip.decode(base64Decode(line))),
      );
      var i = 0;
      int next() => data.getInt16(2 * i++, Endian.little);
      Float32List list(int n, double unit) {
        final out = Float32List(n);
        for (var k = 0; k < n; k++) {
          out[k] = next() * unit;
        }
        return out;
      }

      Uint8List bytes(int n, int max) {
        final out = Uint8List(n);
        for (var k = 0; k < n; k++) {
          final v = next();
          if (v < 0 || v > max) throw const FormatException();
          out[k] = v;
        }
        return out;
      }

      if (next() != _version) return null;
      final index = next(), points = next(), skylines = next();
      if (index < 0 || points < 1 || skylines < 1) return null;
      final start = index * pointsPerSection * stepM;
      final cells = points * 2 * strips.length;
      return EnvironmentSection(
        index: index,
        points: points,
        land: bytes(cells, Land.values.length - 1),
        rise: list(cells, _unit),
        overWater: bytes(points, 1),
        roadHalf: bytes(points, 60),
        nearSkyline: list(skylines * skylineDirections, _skyUnit),
        farSkyline: list(skylines * skylineDirections, _skyUnit),
        lines: [
          for (var n = next(); n > 0; n--)
            () {
              final kind = LineKind.values[next()];
              final count = next();
              final at = Float32List(count), lateral = Float32List(count);
              for (var k = 0; k < count; k++) {
                at[k] = start + next() * _alongUnit;
                lateral[k] = next() * _unit;
              }
              return EnvironmentLine(kind, at, lateral);
            }(),
        ],
        buildings: [
          for (var n = next(); n > 0; n--)
            EnvironmentBuilding(
              at: start + next() * _alongUnit,
              lateral: next() * _unit,
              halfLength: next() * _unit,
              halfWidth: next() * _unit,
              height: next() * _unit,
              angle: next() * _angleUnit,
              city: next() == 1,
            ),
        ],
      );
    } on Object {
      return null; // Half written line; the section is made again.
    }
  }
}

/// The sections known so far. Tells its listeners about new ones.
class RouteEnvironment extends ChangeNotifier {
  RouteEnvironment(RouteProfile route)
    : stepM = route.stepM,
      _sections = List.filled(
        (route.elevation.length / EnvironmentSection.pointsPerSection).ceil(),
        null,
      );

  final double stepM;
  final List<EnvironmentSection?> _sections;

  int get sectionCount => _sections.length;
  int get loadedCount => _sections.where((s) => s != null).length;
  bool get complete => !_sections.contains(null);
  bool get isEmpty => loadedCount == 0;

  double get sectionM => EnvironmentSection.pointsPerSection * stepM;

  int indexAt(double meters) =>
      (meters / sectionM).floor().clamp(0, _sections.length - 1);

  EnvironmentSection? operator [](int index) => _sections[index];
  EnvironmentSection? at(double meters) => _sections[indexAt(meters)];

  void add(Iterable<EnvironmentSection> sections) {
    for (final s in sections) {
      if (s.index < _sections.length) _sections[s.index] = s;
    }
    notifyListeners();
  }
}
