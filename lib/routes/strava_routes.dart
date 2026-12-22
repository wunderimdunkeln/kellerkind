/// Loads the rider's own rides and saved routes from Strava as routes to
/// ride indoors.
library;

import '../coach/strava_history.dart';
import '../export/strava/strava_client.dart';
import 'route_profile.dart';

enum RouteKind {
  activity('Gefahrene Touren'),
  saved('Gespeicherte Routen');

  const RouteKind(this.label);
  final String label;
}

/// One entry of the route list. The elevation profile is only loaded when
/// the rider opens it.
class RouteSummary {
  const RouteSummary({
    required this.kind,
    required this.stravaId,
    required this.name,
    required this.distanceM,
    required this.gainM,
    this.date,
  });

  final RouteKind kind;

  /// As text: route ids are longer than some JSON readers can handle.
  final String stravaId;
  final String name;
  final double distanceM;
  final double gainM;
  final DateTime? date;

  /// Key of the route on this computer.
  String get id => '${kind == RouteKind.activity ? 'a' : 'r'}$stravaId';

  Uri get stravaUrl => Uri.parse(
    'https://www.strava.com/'
    '${kind == RouteKind.activity ? 'activities' : 'routes'}/$stravaId',
  );

  Map<String, dynamic> toJson() => {
    'kind': kind.name,
    'stravaId': stravaId,
    'name': name,
    'distance': distanceM,
    'gain': gainM,
    'date': ?date?.toUtc().toIso8601String(),
  };

  factory RouteSummary.fromJson(Map<String, dynamic> j) => RouteSummary(
    kind: RouteKind.values.byName(j['kind'] as String),
    stravaId: j['stravaId'] as String,
    name: j['name'] as String,
    distanceM: (j['distance'] as num).toDouble(),
    gainM: (j['gain'] as num).toDouble(),
    date: DateTime.tryParse('${j['date']}'),
  );
}

/// One page of the list; [hasMore] tells whether another one may follow.
typedef RoutePage = ({List<RouteSummary> routes, bool hasMore});

class StravaRoutes {
  StravaRoutes(this.client);
  final StravaClient client;

  static const _pageSize = 50;

  Future<RoutePage> list(RouteKind kind, {int page = 1}) async {
    final raw = kind == RouteKind.activity
        ? await client.latestActivities(page: page, perPage: _pageSize)
        : await client.savedRoutes(page: page, perPage: _pageSize);
    return (
      routes: [
        for (final j in raw)
          ?(kind == RouteKind.activity ? _fromActivity(j) : _fromRoute(j)),
      ],
      hasMore: raw.length >= _pageSize,
    );
  }

  static String _id(Map<String, dynamic> j) => '${j['id_str'] ?? j['id']}';

  /// Null for activities that are no rides outside. Indoor rides are marked
  /// as trainer or virtual; those uploaded without either mark (Kellerkind's
  /// own, for example) have no start position.
  static RouteSummary? _fromActivity(Map<String, dynamic> j) {
    final a = StravaActivity.fromApi(j);
    final distance = a.distanceM ?? 0;
    if (!a.isRide || distance < RouteProfile.minLengthM) return null;
    if (a.trainer || a.sportType == 'VirtualRide') return null;
    if (j['start_latlng'] case List(isNotEmpty: true)) {
      // Ridden outside.
    } else {
      return null;
    }
    return RouteSummary(
      kind: RouteKind.activity,
      stravaId: _id(j),
      name: a.name,
      distanceM: distance,
      gainM: a.elevationGainM ?? 0,
      date: a.start,
    );
  }

  static RouteSummary? _fromRoute(Map<String, dynamic> j) {
    final distance = (j['distance'] as num?)?.toDouble() ?? 0;
    // Type 1 is a ride, 2 a run; other values only appear for new sports.
    if (j['type'] == 2 || distance < RouteProfile.minLengthM) return null;
    return RouteSummary(
      kind: RouteKind.saved,
      stravaId: _id(j),
      name: j['name'] as String? ?? 'Route',
      distanceM: distance,
      gainM: (j['elevation_gain'] as num?)?.toDouble() ?? 0,
      date: DateTime.tryParse('${j['created_at']}'),
    );
  }

  Future<RouteProfile> load(RouteSummary s) async {
    final streams = s.kind == RouteKind.activity
        ? await client.activityStreams(s.stravaId)
        : await client.routeStreams(s.stravaId);
    List<double> numbers(String key) => [
      for (final v in streams[key] ?? const []) (v as num).toDouble(),
    ];
    final track = [
      for (final p in streams['latlng'] ?? const [])
        [for (final v in p as List) (v as num).toDouble()],
    ];
    return RouteProfile.fromStreams(
      id: s.id,
      name: s.name,
      distance: numbers('distance'),
      altitude: numbers('altitude'),
      track: track.isEmpty ? null : track,
    );
  }
}
