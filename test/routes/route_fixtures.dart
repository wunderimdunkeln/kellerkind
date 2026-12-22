import 'dart:math' as math;

import 'package:kellerkind/routes/route_profile.dart';

/// 10 km with GPS noise: 2 km flat, 3 km at 6 %, 2 km down at 5 %, flat to
/// the end, with a bend to the right after 1 km.
RouteProfile hillRoute({String id = 'a1', double noise = 0}) {
  final s = hillStreams(noise: noise);
  return RouteProfile.fromStreams(
    id: id,
    name: 'Hausrunde über den Berg',
    distance: s.distance,
    altitude: s.altitude,
    track: s.track,
  );
}

({List<double> distance, List<double> altitude, List<List<double>> track})
hillStreams({double noise = 0}) {
  final random = math.Random(3);
  final distance = <double>[], altitude = <double>[], track = <List<double>>[];
  var lat = 48.0, lng = 11.0;
  for (var d = 0.0; d <= 10000; d += 8) {
    final up = (d - 2000).clamp(0, 3000) * 0.06;
    final down = (d - 5000).clamp(0, 2000) * 0.05;
    distance.add(d);
    altitude.add(400 + up - down + (random.nextDouble() - 0.5) * 2 * noise);
    track.add([lat, lng]);
    // North first, then east.
    final heading = ((d - 1000) / 200).clamp(0.0, 1.0) * math.pi / 2;
    lat += 8 * math.cos(heading) / 111320;
    lng += 8 * math.sin(heading) / (111320 * math.cos(lat * math.pi / 180));
  }
  return (distance: distance, altitude: altitude, track: track);
}
