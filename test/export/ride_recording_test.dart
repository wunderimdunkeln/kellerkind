import 'package:flutter_test/flutter_test.dart';
import 'package:kellerkind/export/ride_recording.dart';

import 'fit_test_helpers.dart';

void main() {
  test('summary of a steady ride', () {
    final ride = sampleRide();
    final s = ride.summary;
    expect(ride.elapsed, const Duration(seconds: 1260));
    expect(ride.timerTime, const Duration(seconds: 1200));
    expect(s.avgPower, 200);
    expect(s.normalizedPower, 200);
    expect(s.intensityFactor, closeTo(0.8, 1e-9));
    // 1200 s * 200 W * 0.8 / (250 * 3600) * 100
    expect(s.tss, closeTo(21.33, 0.01));
    expect(s.kilojoules, 240);
    expect(ride.distanceMeters, closeTo(1198 * 30 / 3.6, 0.5));
  });

  test('normalized power weights hard efforts', () {
    var now = DateTime.utc(2026);
    final rec = RideRecorder(clock: () => now)..start();
    for (var i = 0; i < 600; i++) {
      rec.addSample(powerWatts: (i ~/ 60).isEven ? 100 : 300);
      now = now.add(const Duration(seconds: 1));
    }
    final s = rec.finish().summary;
    expect(s.avgPower, 200);
    expect(s.normalizedPower, greaterThan(220));
  });

  test('samples while paused are ignored', () {
    var now = DateTime.utc(2026);
    final rec = RideRecorder(clock: () => now)..start();
    rec.addSample(powerWatts: 100);
    rec.pause();
    rec.addSample(powerWatts: 999);
    expect(rec.sampleCount, 1);
  });
}
