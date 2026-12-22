import '../theme/tokens.dart';
import 'route_profile.dart';

/// `2,3 km` or `850 m`.
String formatDistance(double meters) => meters >= 1000
    ? '${(meters / 1000).toStringAsFixed(1).replaceAll('.', ',')} km'
    : '${(meters / 10).round() * 10} m';

/// `6,4 %`, never `-0,0 %`.
String formatGrade(double percent) {
  final tenths = (percent * 10).round();
  return '${tenths < 0 ? '−' : ''}${tenths.abs() ~/ 10},${tenths.abs() % 10} %';
}

/// What the coach says at this point of the route, or null. Made from the
/// profile alone, so every route has hints without anyone writing them.
String? routeCueAt(RouteProfile route, double distance) {
  final left = route.lengthM - distance;
  final climb = route.climbAt(distance);
  if (climb != null) {
    final done = distance - climb.startM;
    final toTop = climb.endM - distance;
    if (done < 80) {
      return 'Anstieg: ${formatDistance(climb.lengthM)} mit '
          '${formatGrade(climb.grade)}. Ruhig anfahren, die Kraft '
          'einteilen.';
    }
    if (climb.lengthM > 1500 && (done - climb.lengthM / 2).abs() < 40) {
      return 'Halber Anstieg geschafft. Schultern locker, gleichmäßig '
          'weitertreten.';
    }
    if (toTop < 150) return 'Gleich oben! Bis über die Kuppe durchziehen.';
    return null;
  }
  final next = route.nextClimb(distance);
  if (next != null && next.startM - distance < 250) {
    return 'Gleich geht es bergauf: '
        '${formatDistance(next.lengthM)} mit ${formatGrade(next.grade)}. '
        'Rechtzeitig runterschalten.';
  }
  if (distance < 200) {
    final n = route.climbs.length;
    return switch (n) {
      0 => 'Locker einrollen. Heute wartet kein längerer Anstieg.',
      1 => 'Locker einrollen. Heute wartet ein Anstieg.',
      _ => 'Locker einrollen. Heute warten $n Anstiege.',
    };
  }
  if (left < 1000 && left > 850) {
    return 'Letzter Kilometer. Alles raus, was noch da ist!';
  }
  if ((distance - route.lengthM / 2).abs() < 75) {
    return 'Halbzeit! Noch ${formatDistance(route.lengthM / 2)}.';
  }
  final before = distance - 150;
  if (before > 0 &&
      route.gradeAt(distance) < -3 &&
      route.gradeAt(before) > -1) {
    return 'Es geht bergab. Beine lockern, trinken, rollen lassen.';
  }
  return null;
}

/// Colour of a grade: the zone colours, as steeper also means harder.
PowerZone gradeZone(double percent) => switch (percent) {
  < 1 => PowerZone.z1,
  < 3 => PowerZone.z2,
  < 5 => PowerZone.z3,
  < 7 => PowerZone.z4,
  < 9 => PowerZone.z5,
  < 12 => PowerZone.z6,
  _ => PowerZone.z7,
};
