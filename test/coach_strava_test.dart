import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kellerkind/coach/coach_store.dart';
import 'package:kellerkind/coach/goals.dart';
import 'package:kellerkind/coach/history.dart';
import 'package:kellerkind/coach/strava_history.dart';
import 'package:kellerkind/workouts/workout.dart';

Map<String, dynamic> _api({
  int id = 1,
  String type = 'VirtualRide',
  String start = '2026-12-10T17:00:00Z',
  int moving = 3600,
  double? np,
  bool device = true,
  double? hr,
  double? maxHr,
}) => {
  'id': id,
  'name': 'Fahrt $id',
  'sport_type': type,
  'start_date': start,
  'moving_time': moving,
  'trainer': true,
  'weighted_average_watts': ?np,
  'device_watts': device,
  'average_heartrate': ?hr,
  'max_heartrate': ?maxHr,
};

void main() {
  group('Belastung aus Strava', () {
    test('mit Leistungsmesser: IF aus normalisierter Leistung', () {
      final a = StravaActivity.fromApi(_api(np: 180));
      final l = estimateActivityLoad(a, ftp: 200);
      expect(l.source, IntensitySource.power);
      expect(l.intensity, closeTo(0.9, 1e-9));
      expect(l.tss, closeTo(81, 0.01));
    });

    test('geschätzte Leistung zählt nicht, dann Puls', () {
      final a = StravaActivity.fromApi(_api(np: 250, device: false, hr: 150));
      final l = estimateActivityLoad(a, ftp: 200, athleteMaxHr: 190);
      expect(l.source, IntensitySource.heartRate);
      expect(l.intensity, closeTo(150 / (190 * 0.89), 1e-9));
    });

    test('ohne alles: pauschal nach Sportart', () {
      final run = StravaActivity.fromApi(_api(type: 'Run', device: false));
      expect(estimateActivityLoad(run, ftp: 200).intensity, 0.75);
      final ride = StravaActivity.fromApi(_api(type: 'Ride', device: false));
      expect(estimateActivityLoad(ride, ftp: 200).intensity, 0.65);
    });

    test('Kategorie aus der Intensität', () {
      expect(categoryForIntensity(0.5), WorkoutCategory.recovery);
      expect(categoryForIntensity(0.7), WorkoutCategory.endurance);
      expect(categoryForIntensity(0.8), WorkoutCategory.tempo);
      expect(categoryForIntensity(0.88), WorkoutCategory.sweetspot);
      expect(categoryForIntensity(0.97), WorkoutCategory.threshold);
    });

    test('kurze Aktivitäten fallen weg, Läufe zählen als Grundlage', () {
      final rides = stravaRides([
        StravaActivity.fromApi(_api(id: 1, moving: 300)),
        StravaActivity.fromApi(_api(id: 2, type: 'Run', device: false)),
        StravaActivity.fromApi(_api(id: 3, np: 190)),
      ], ftp: 200);
      expect(rides.map((r) => r.workoutId), ['strava:2', 'strava:3']);
      expect(rides[0].category, WorkoutCategory.endurance);
      expect(rides[1].category, WorkoutCategory.threshold);
      expect(rides[1].isHard, isTrue);
      expect(rides[1].level, isNull);
    });

    test('eigene Fahrt und ihr Strava-Upload zählen nur einmal', () {
      final own = TrainingHistory([
        CompletedRide(
          date: DateTime.utc(2026, 12, 10, 17, 2),
          workoutId: 'kk-sweetspot-3x12',
          category: WorkoutCategory.sweetspot,
          durationSec: 3840,
          tss: 69,
        ),
      ]);
      final strava = stravaRides([
        StravaActivity.fromApi(_api(id: 1, np: 170)),
        StravaActivity.fromApi(_api(id: 2, start: '2026-12-11T07:00:00Z')),
      ], ftp: 200);
      final all = combineWithStrava(own, strava);
      expect(all.rides.map((r) => r.workoutId), [
        'kk-sweetspot-3x12',
        'strava:2',
      ]);
    });
  });

  group('CoachStore', () {
    final now = DateTime.utc(2026, 12, 18);

    test('erster Abgleich lädt 180 Tage, danach ab der neuesten Fahrt', () {
      final s = CoachStore();
      expect(s.syncFrom(now), now.subtract(const Duration(days: 180)));
      s.mergeActivities([
        StravaActivity.fromApi(_api(id: 1, start: '2026-12-01T10:00:00Z')),
        StravaActivity.fromApi(_api(id: 2, start: '2026-12-10T10:00:00Z')),
      ], now);
      expect(s.syncFrom(now), DateTime.utc(2026, 12, 9, 10));
      expect(s.lastStravaSync, now);
    });

    test('doppelte IDs werden ersetzt, Altes fällt weg', () {
      final s = CoachStore();
      s.mergeActivities([
        StravaActivity.fromApi(_api(id: 1, start: '2026-01-01T10:00:00Z')),
        StravaActivity.fromApi(_api(id: 2, moving: 1000)),
      ], now);
      s.mergeActivities([
        StravaActivity.fromApi(_api(id: 2, moving: 2000)),
      ], now);
      expect(s.activities.map((a) => (a.id, a.movingSec)), [(2, 2000)]);
    });

    test('Datei hin und zurück', () async {
      final dir = await Directory.systemTemp.createTemp('coach');
      addTearDown(() => dir.delete(recursive: true));
      final f = File('${dir.path}/coach.json');
      final s = CoachStore(
        goal: TrainingGoal.climbing,
        minutes: 90,
      )..mergeActivities([StravaActivity.fromApi(_api(np: 200, hr: 140))], now);
      await s.save(f);
      final back = await CoachStore.load(f);
      expect(back.goal, TrainingGoal.climbing);
      expect(back.minutes, 90);
      expect(back.activities.single.weightedWatts, 200);
      expect(back.activities.single.averageHr, 140);
      expect(back.lastStravaSync, now);
      expect(jsonDecode(await f.readAsString()), isA<Map<String, dynamic>>());
    });

    test('beschädigte Datei ergibt leeren Speicher', () async {
      final dir = await Directory.systemTemp.createTemp('coach');
      addTearDown(() => dir.delete(recursive: true));
      final f = File('${dir.path}/coach.json')..writeAsStringSync('{kaputt');
      expect((await CoachStore.load(f)).activities, isEmpty);
    });
  });
}
