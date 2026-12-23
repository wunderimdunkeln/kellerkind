/// A route to ride indoors: elevation and bends at a fixed spacing, made
/// from the raw data of a Strava activity or saved route.
///
/// Only what the ride needs is kept: at most [RouteProfile.maxPoints] points
/// of eleven bytes each, so a route takes about 60 KB however long it is.
/// The points can be moved onto the roads of the map (`road_matcher.dart`).
/// Their position is only used to look up what really stands
/// there (see `environment/`); the road itself is drawn from the bends.
library;

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

/// Marks rides on a route in the training history (`workoutId`).
const routeWorkoutPrefix = 'route:';

/// Raw data that can't be turned into a route. [message] is for the user.
class RouteDataException implements Exception {
  const RouteDataException(this.message);
  final String message;

  @override
  String toString() => 'RouteDataException: $message';
}

/// A stretch that goes up for a while.
class Climb {
  const Climb(this.startM, this.endM, this.gainM);
  final double startM;
  final double endM;
  final double gainM;

  double get lengthM => endM - startM;

  /// Average grade in percent.
  double get grade => gainM / lengthM * 100;
}

class RouteProfile {
  RouteProfile({
    required this.id,
    required this.name,
    required this.stepM,
    required this.elevation,
    required this.bends,
    this.track,
    this.roadShare,
    this.surveyedShare,
  }) : assert(elevation.length >= 2 && bends.length == elevation.length),
       assert(track == null || track.length == elevation.length);

  /// Shortest spacing of the points; longer routes use a wider one.
  static const minStepM = 20.0;
  static const maxPoints = 4000;
  static const minLengthM = 500.0;

  /// Steeper than this is noise in the GPS data or not rideable indoors.
  static const maxGrade = 25.0;

  /// Half width of the elevation smoothing. GPS elevation jitters by a few
  /// metres, which over a short distance would be a wall.
  static const smoothingM = 60.0;

  /// Unique per source, e.g. `a123` (activity) or `r456` (saved route).
  final String id;
  final String name;

  /// Distance between two points in metres.
  final double stepM;

  /// Smoothed elevation in metres.
  final Float32List elevation;

  /// Change of direction at each point in degrees, right is positive.
  final Int8List bends;

  /// Where the points are; null for routes without a GPS track.
  final RouteTrack? track;

  /// Share of the points (0 to 1) that lie on a road or path of the map; null
  /// as long as the track is the recorded one (see `road_matcher.dart`).
  final double? roadShare;

  /// Share of the points (0 to 1) whose elevation comes from a survey of the
  /// terrain; null as long as nobody looked (see `surveyed_heights.dart`).
  final double? surveyedShare;

  /// The same route with its points at other places.
  RouteProfile onRoads(RouteTrack track, double share) => RouteProfile(
    id: id,
    name: name,
    stepM: stepM,
    elevation: elevation,
    bends: _bendsOf(track.lat, track.lng),
    track: track,
    roadShare: share,
    surveyedShare: surveyedShare,
  );

  /// The same route with other elevations.
  RouteProfile withElevation(Float32List elevation, double share) =>
      RouteProfile(
        id: id,
        name: name,
        stepM: stepM,
        elevation: elevation,
        bends: bends,
        track: track,
        roadShare: roadShare,
        surveyedShare: share,
      );

  double get lengthM => (elevation.length - 1) * stepM;

  /// Climbed metres. Follows the smoothed elevation, so it is usually a
  /// little below what Strava shows for the ride.
  late final double gainM = _gain();

  /// Steepest uphill grade in percent.
  late final double steepest = _steepest();
  late final double lowest = elevation.reduce(math.min);
  late final double highest = elevation.reduce(math.max);
  late final List<Climb> climbs = _findClimbs();

  /// Builds a route from the raw streams: [distance] in metres (never
  /// decreasing), [altitude] in metres and, if there is one, the track as
  /// `[lat, lng]` pairs.
  factory RouteProfile.fromStreams({
    required String id,
    required String name,
    required List<double> distance,
    required List<double> altitude,
    List<List<double>>? track,
  }) {
    final n = math.min(distance.length, altitude.length);
    if (n < 2) {
      throw const RouteDataException(
        'Zu dieser Strecke gibt es kein Höhenprofil.',
      );
    }
    final start = distance.first;
    final length = distance[n - 1] - start;
    if (length < minLengthM) {
      throw const RouteDataException('Die Strecke ist zu kurz.');
    }
    // Whole steps, so the last point is exactly the end of the route.
    final steps = (length / minStepM).floor().clamp(1, maxPoints - 1);
    final step = length / steps;
    final hasTrack = track != null && track.length >= n;

    final raw = Float64List(steps + 1);
    final lat = Float64List(steps + 1);
    final lng = Float64List(steps + 1);
    var j = 0;
    for (var i = 0; i <= steps; i++) {
      final d = start + i * step;
      while (j < n - 2 && distance[j + 1] < d) {
        j++;
      }
      final span = distance[j + 1] - distance[j];
      final f = span <= 0 ? 1.0 : ((d - distance[j]) / span).clamp(0.0, 1.0);
      raw[i] = altitude[j] + (altitude[j + 1] - altitude[j]) * f;
      if (hasTrack) {
        lat[i] = track[j][0] + (track[j + 1][0] - track[j][0]) * f;
        lng[i] = track[j][1] + (track[j + 1][1] - track[j][1]) * f;
      }
    }
    final radius = (smoothingM / step).round();
    // Averaging twice removes the corners a single pass leaves behind.
    final smooth = average(average(raw, radius), radius);
    return RouteProfile(
      id: id,
      name: name,
      stepM: step,
      elevation: Float32List.fromList(smooth),
      bends: hasTrack ? _bendsOf(lat, lng) : _inventBends(id, steps + 1),
      track: hasTrack ? RouteTrack(lat, lng) : null,
    );
  }

  /// The average of up to [radius] points to both sides.
  static Float64List average(Float64List v, int radius) {
    if (radius < 1) return v;
    final out = Float64List(v.length);
    for (var i = 0; i < v.length; i++) {
      // Narrower at the ends, so start and finish keep their elevation.
      final r = math.min(radius, math.min(i, v.length - 1 - i));
      var sum = 0.0;
      for (var k = i - r; k <= i + r; k++) {
        sum += v[k];
      }
      out[i] = sum / (2 * r + 1);
    }
    return out;
  }

  static Int8List _bendsOf(Float64List lat, Float64List lng) {
    final out = Int8List(lat.length);
    double? last;
    for (var i = 0; i < lat.length - 1; i++) {
      final dy = lat[i + 1] - lat[i];
      final dx = (lng[i + 1] - lng[i]) * math.cos(lat[i] * math.pi / 180);
      // Standing still has no direction (1e-5 degrees is about a metre).
      if (dx.abs() + dy.abs() < 1e-5) continue;
      final heading = math.atan2(dx, dy) * 180 / math.pi;
      if (last != null) {
        final turn = (heading - last + 540) % 360 - 180;
        out[i] = turn.round().clamp(-127, 127);
      }
      last = heading;
    }
    return out;
  }

  /// Gentle bends for rides without a track (indoor or virtual), the same
  /// ones every time.
  static Int8List _inventBends(String id, int count) {
    final random = math.Random(stableHash(id));
    final out = Int8List(count);
    var i = 5;
    while (i < count) {
      final length = 4 + random.nextInt(12);
      final perPoint = random.nextInt(9) - 4;
      for (var k = 0; k < length && i < count; k++, i++) {
        out[i] = perPoint;
      }
      i += 5 + random.nextInt(30);
    }
    return out;
  }

  double _at(Float32List v, double meters) {
    final x = (meters / stepM).clamp(0.0, v.length - 1.0);
    final i = math.min(x.floor(), v.length - 2);
    return v[i] + (v[i + 1] - v[i]) * (x - i);
  }

  double elevationAt(double meters) => _at(elevation, meters);

  /// Grade in percent at point [i].
  double _gradeOf(int i) {
    final a = math.max(0, i - 1);
    final b = math.min(elevation.length - 1, i + 1);
    final g = (elevation[b] - elevation[a]) / ((b - a) * stepM) * 100;
    return g.clamp(-maxGrade, maxGrade);
  }

  /// Grade in percent, changing gradually from point to point.
  double gradeAt(double meters) {
    final x = (meters / stepM).clamp(0.0, elevation.length - 1.0);
    final i = math.min(x.floor(), elevation.length - 2);
    final a = _gradeOf(i);
    return a + (_gradeOf(i + 1) - a) * (x - i);
  }

  /// Direction change per metre at [meters], in degrees.
  double bendAt(double meters) {
    final i = (meters / stepM).round();
    return i < 0 || i >= bends.length ? 0 : bends[i] / stepM;
  }

  double _gain() {
    var sum = 0.0;
    for (var i = 1; i < elevation.length; i++) {
      sum += math.max(0, elevation[i] - elevation[i - 1]);
    }
    return sum;
  }

  double _steepest() {
    var g = 0.0;
    for (var i = 0; i < elevation.length; i++) {
      g = math.max(g, _gradeOf(i));
    }
    return g;
  }

  /// The climb at [meters], or null between climbs.
  Climb? climbAt(double meters) {
    for (final c in climbs) {
      if (meters < c.startM) return null;
      if (meters < c.endM) return c;
    }
    return null;
  }

  /// The first climb that starts after [meters].
  Climb? nextClimb(double meters) {
    for (final c in climbs) {
      if (c.startM > meters) return c;
    }
    return null;
  }

  static const _minClimbLengthM = 400.0;
  static const _minClimbGainM = 15.0;
  static const _minClimbGrade = 2.5;

  /// Going down this much ends a climb; a shorter dip does not.
  static const _dipM = 8.0;

  /// So does a flat stretch of this length.
  static const _flatM = 400.0;

  List<Climb> _findClimbs() {
    final out = <Climb>[];
    var i = 0;
    while (i < elevation.length - 1) {
      if (_gradeOf(i) < 2) {
        i++;
        continue;
      }
      final start = i;
      var top = i;
      for (var k = i + 1; k < elevation.length; k++) {
        if (elevation[k] >= elevation[top] + 0.01 * (k - top) * stepM) {
          top = k;
        } else if (elevation[k] < elevation[top] - _dipM ||
            (k - top) * stepM > _flatM) {
          break;
        }
      }
      final c = Climb(
        start * stepM,
        top * stepM,
        elevation[top] - elevation[start],
      );
      if (top > start &&
          c.lengthM >= _minClimbLengthM &&
          c.gainM >= _minClimbGainM &&
          c.grade >= _minClimbGrade) {
        out.add(c);
      }
      i = math.max(top, start + 1);
    }
    return out;
  }

  /// Elevation as differences in steps of [_unitM], two bytes per point,
  /// then the bends with one byte per point.
  static const _unitM = 0.05;

  Map<String, dynamic> toJson() {
    final n = elevation.length;
    final data = ByteData(n * 3);
    // Differences to the stored value, so rounding does not add up.
    var stored = 0;
    final base = elevation.first;
    for (var i = 0; i < n; i++) {
      final diff = ((elevation[i] - base) / _unitM).round() - stored;
      final d = diff.clamp(-32768, 32767);
      stored += d;
      data
        ..setInt16(i * 2, d, Endian.little)
        ..setInt8(n * 2 + i, bends[i]);
    }
    return {
      'id': id,
      'name': name,
      'step': stepM,
      'base': base,
      'points': n,
      'data': base64Encode(data.buffer.asUint8List()),
      'track': ?track?.encode(),
      'roadShare': ?roadShare,
      'surveyedShare': ?surveyedShare,
    };
  }

  factory RouteProfile.fromJson(Map<String, dynamic> j) {
    final n = j['points'] as int;
    final bytes = base64Decode(j['data'] as String);
    final track = j['track'] as String?;
    if (n < 2 || bytes.length != n * 3) {
      throw const FormatException('Streckendaten unvollständig');
    }
    final data = ByteData.sublistView(bytes);
    final base = (j['base'] as num).toDouble();
    final elevation = Float32List(n);
    var stored = 0;
    for (var i = 0; i < n; i++) {
      stored += data.getInt16(i * 2, Endian.little);
      elevation[i] = base + stored * _unitM;
    }
    return RouteProfile(
      id: j['id'] as String,
      name: j['name'] as String,
      stepM: (j['step'] as num).toDouble(),
      elevation: elevation,
      bends: Int8List.fromList([
        for (var i = 0; i < n; i++) data.getInt8(n * 2 + i),
      ]),
      track: track == null ? null : RouteTrack.decode(track, n),
      roadShare: (j['roadShare'] as num?)?.toDouble(),
      surveyedShare: (j['surveyedShare'] as num?)?.toDouble(),
    );
  }
}

/// Latitude and longitude of the points of a route.
class RouteTrack {
  const RouteTrack(this.lat, this.lng) : assert(lat.length == lng.length);
  final Float64List lat;
  final Float64List lng;

  int get length => lat.length;

  /// Millionths of a degree (about 10 cm), four bytes per value.
  static const _unit = 1e6;

  String encode() {
    final data = ByteData(length * 8);
    for (var i = 0; i < length; i++) {
      data
        ..setInt32(i * 8, (lat[i] * _unit).round(), Endian.little)
        ..setInt32(i * 8 + 4, (lng[i] * _unit).round(), Endian.little);
    }
    return base64Encode(data.buffer.asUint8List());
  }

  factory RouteTrack.decode(String text, int points) {
    final bytes = base64Decode(text);
    if (bytes.length != points * 8) {
      throw const FormatException('Streckenverlauf unvollständig');
    }
    final data = ByteData.sublistView(bytes);
    final lat = Float64List(points), lng = Float64List(points);
    for (var i = 0; i < points; i++) {
      lat[i] = data.getInt32(i * 8, Endian.little) / _unit;
      lng[i] = data.getInt32(i * 8 + 4, Endian.little) / _unit;
    }
    return RouteTrack(lat, lng);
  }
}

/// A hash that stays the same between app starts ([String.hashCode] is not
/// guaranteed to), so a route always gets the same scenery.
int stableHash(String s) {
  var h = 0x811C9DC5;
  for (final c in s.codeUnits) {
    h = ((h ^ c) * 0x01000193) & 0xFFFFFFFF;
  }
  return h;
}
