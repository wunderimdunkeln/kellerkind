import 'package:flutter_test/flutter_test.dart';
import 'package:kellerkind/coach/coach_store.dart';
import 'package:kellerkind/coach/speed_from_strava.dart';
import 'package:kellerkind/coach/strava_history.dart';
import 'package:kellerkind/export/ride_recording.dart';
import 'package:kellerkind/export/speed_profile.dart';

StravaActivity ride({
  int id = 1,
  String sport = 'Ride',
  bool trainer = false,
  bool deviceWatts = true,
  double km = 60,
  double climb = 150,
  double kmh = 30,
  double watts = 200,
}) => StravaActivity(
  id: id,
  name: 'R$id',
  sportType: sport,
  start: DateTime.utc(2026, 7, id),
  movingSec: (km / kmh * 3600).round(),
  trainer: trainer,
  deviceWatts: deviceWatts,
  averageWatts: watts,
  distanceM: km * 1000,
  elevationGainM: climb,
  averageSpeedMs: kmh / 3.6,
);

void main() {
  group('SpeedProfile', () {
    final p = SpeedProfile.standard(riderKg: 85);

    test('steady speed is plausible and rises with power', () {
      expect(p.steadyKmh(0), 0);
      final s150 = p.steadyKmh(150);
      final s200 = p.steadyKmh(200);
      final s300 = p.steadyKmh(300);
      expect(s200, inInclusiveRange(29, 34));
      expect(s150, lessThan(s200));
      expect(s300, greaterThan(s200));
    });

    test('cdAFor inverts steadyKmh', () {
      final v = p.steadyKmh(220) / 3.6;
      final cdA = SpeedProfile.cdAFor(watts: 220, speedMs: v, massKg: p.massKg);
      expect(cdA, closeTo(p.cdA, 1e-3));
    });

    test('step accelerates to steady speed and coasts down', () {
      var v = 0.0;
      for (var i = 0; i < 120; i++) {
        v = p.step(v, 200, 1);
      }
      expect(v * 3.6, closeTo(p.steadyKmh(200), 0.2));
      final rolling = p.step(v, 0, 1);
      expect(rolling, greaterThan(v * 0.9), reason: 'inertia');
      expect(rolling, lessThan(v));
    });
  });

  group('speedProfileFromStrava', () {
    // Rides generated from a known CdA of 0.28 at 85 kg.
    final truth = SpeedProfile(cdA: 0.28, massKg: 85 + SpeedProfile.bikeKg);
    StravaActivity exact(int id, double watts) =>
        ride(id: id, watts: watts, kmh: truth.steadyKmh(watts));

    test('fits CdA from flat outdoor power rides', () {
      final p = speedProfileFromStrava([
        exact(1, 180),
        exact(2, 210),
        exact(3, 240),
      ], riderKg: 85);
      expect(p.isFitted, isTrue);
      expect(p.ridesUsed, 3);
      expect(p.cdA, closeTo(0.28, 0.005));
    });

    test('ignores indoor, estimated power, hilly, short and gravel rides', () {
      final p = speedProfileFromStrava([
        exact(1, 200),
        exact(2, 200),
        ride(id: 3, trainer: true),
        ride(id: 4, deviceWatts: false),
        ride(id: 5, climb: 900),
        ride(id: 6, km: 10),
        ride(id: 7, sport: 'GravelRide'),
      ], riderKg: 85);
      expect(p.isFitted, isFalse, reason: 'only 2 usable rides');
      expect(p.cdA, SpeedProfile.defaultCdA);
    });

    test('drops implausible values (drafting, tailwind)', () {
      final p = speedProfileFromStrava([
        exact(1, 200),
        exact(2, 220),
        exact(3, 240),
        ride(id: 4, watts: 120, kmh: 40), // group ride in the draft
      ], riderKg: 85);
      expect(p.ridesUsed, 3);
    });
  });

  test('recorder uses the profile for speed and distance', () {
    var now = DateTime.utc(2026);
    final p = SpeedProfile.standard(riderKg: 85);
    final rec = RideRecorder(clock: () => now)
      ..speedProfile = p
      ..start();
    for (var i = 0; i < 600; i++) {
      // Trainer reports 50 km/h; it must be ignored.
      rec.addSample(powerWatts: 200, speedKmh: 50);
      now = now.add(const Duration(seconds: 1));
    }
    final ride = rec.finish();
    final steady = p.steadyKmh(200);
    expect(ride.samples.last.speedKmh, closeTo(steady, 0.2));
    // 10 min at ~steady speed, minus a little for the start.
    expect(
      ride.distanceMeters,
      inInclusiveRange(steady / 3.6 * 599 - 200, steady / 3.6 * 599),
    );
  });

  test('data saved by older versions triggers one full Strava reload', () {
    final now = DateTime.utc(2026, 12, 21);
    final old = CoachStore.fromJson({
      'stravaActivities': [ride(id: 20).toJson()],
    });
    final oldest = now.subtract(const Duration(days: CoachStore.keepDays));
    expect(old.syncFrom(now), oldest);
    old.mergeActivities(const [], now);
    final again = CoachStore.fromJson(old.toJson());
    expect(again.syncFrom(now), isNot(oldest));
  });

  test('speed fields survive the local cache', () {
    final a = ride();
    final b = StravaActivity.fromApi(a.toJson());
    expect(b.distanceM, a.distanceM);
    expect(b.elevationGainM, a.elevationGainM);
    expect(b.averageSpeedMs, a.averageSpeedMs);
  });
}
