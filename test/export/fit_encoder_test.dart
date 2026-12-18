import 'package:flutter_test/flutter_test.dart';
import 'package:kellerkind/export/fit_encoder.dart';
import 'package:kellerkind/export/ride_recording.dart';

import 'fit_test_helpers.dart';

void main() {
  test('CRC matches the FIT SDK reference value', () {
    // CRC of ASCII "123456789" with the FIT algorithm (CRC-16/ARC).
    expect(fitCrc('123456789'.codeUnits), 0xBB3D);
  });

  test('header and file CRC are valid', () {
    final bytes = encodeSample();
    expect(bytes[0], 14);
    expect(String.fromCharCodes(bytes.sublist(8, 12)), '.FIT');
    expect(fitCrc(bytes.sublist(0, 12)), bytes[12] | bytes[13] << 8);
    // CRC over the whole file including its trailing CRC is zero.
    expect(fitCrc(bytes), 0);
    final dataSize = bytes[4] | bytes[5] << 8 | bytes[6] << 16 | bytes[7] << 24;
    expect(bytes.length, 14 + dataSize + 2);
  });

  test('writes file_id, records, lap, session, activity', () {
    final msgs = decodeFit(encodeSample());
    final byType = <int, List<Map<int, int>>>{};
    for (final (g, v) in msgs) {
      byType.putIfAbsent(g, () => []).add(v);
    }
    expect(msgs.first.$1, 0, reason: 'file_id first');
    expect(byType[0]!.single[0], 4, reason: 'type activity');
    expect(byType[20]!.length, 1200);
    expect(byType[19]!.length, 1);
    expect(byType[18]!.length, 1);
    expect(byType[34]!.length, 1);

    final rec = byType[20]![100];
    expect(rec[7], 200); // power
    expect(rec[4], 90); // cadence
    expect(rec[3], 140); // hr
    expect(rec[6], 8333); // 30 km/h in mm/s

    final session = byType[18]!.single;
    expect(session[5], 2); // cycling
    expect(session[6], 6); // indoor_cycling
    expect(session[7], 1260 * 1000, reason: 'elapsed incl. pause');
    expect(session[8], 1200 * 1000, reason: 'timer excl. pause');
    expect(session[20], 200); // avg power
    expect(session[34], 200); // NP
    expect(session[45], 250); // FTP
    expect(session[36], 800); // IF 0.8
    // ~10 km in 20 min at 30 km/h
    expect(session[9], closeTo(998333, 1));
  });

  test('pause produces timer stop/start events in order', () {
    final msgs = decodeFit(encodeSample());
    final events = [
      for (final (g, v) in msgs)
        if (g == 21) v[1],
    ];
    expect(events, [0, 4, 0, 4]); // start, stop_all, start, stop_all

    // Timestamps never go backwards.
    var last = 0;
    for (final (_, v) in msgs) {
      final t = v[253];
      if (t == null) continue;
      expect(t, greaterThanOrEqualTo(last));
      last = t;
    }
  });

  test('missing sensors are written as invalid values', () {
    var now = DateTime.utc(2026, 1, 1);
    final rec = RideRecorder(clock: () => now)..start();
    for (var i = 0; i < 5; i++) {
      rec.addSample(powerWatts: 150);
      now = now.add(const Duration(seconds: 1));
    }
    final msgs = decodeFit(FitEncoder.encode(rec.finish()));
    final r = msgs.firstWhere((m) => m.$1 == 20).$2;
    expect(r[7], 150);
    expect(r[3], 0xFF); // no heart rate
    expect(r[4], 0xFF); // no cadence
    expect(r[6], 0xFFFF); // no speed
  });

  test('timestamps use the FIT epoch', () {
    expect(FitEncoder.fitTimestamp(DateTime.utc(1989, 12, 31)), 0);
  });
}
