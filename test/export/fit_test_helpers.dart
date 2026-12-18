import 'dart:typed_data';

import 'package:kellerkind/export/fit_encoder.dart';
import 'package:kellerkind/export/ride_recording.dart';

/// Minimal FIT reader for tests: returns (globalMsgNum, {fieldNum: value}).
List<(int, Map<int, int>)> decodeFit(Uint8List bytes) {
  final d = ByteData.sublistView(bytes);
  final headerSize = d.getUint8(0);
  final dataSize = d.getUint32(4, Endian.little);
  final defs = <int, (int, List<(int, int)>)>{};
  final out = <(int, Map<int, int>)>[];
  var o = headerSize;
  while (o < headerSize + dataSize) {
    final h = d.getUint8(o++);
    final local = h & 0x0F;
    if (h & 0x40 != 0) {
      final global = d.getUint16(o + 2, Endian.little);
      final n = d.getUint8(o + 4);
      o += 5;
      final fields = <(int, int)>[];
      for (var i = 0; i < n; i++) {
        fields.add((d.getUint8(o), d.getUint8(o + 1)));
        o += 3;
      }
      defs[local] = (global, fields);
    } else {
      final (global, fields) = defs[local]!;
      final values = <int, int>{};
      for (final (num, size) in fields) {
        values[num] = switch (size) {
          1 => d.getUint8(o),
          2 => d.getUint16(o, Endian.little),
          _ => d.getUint32(o, Endian.little),
        };
        o += size;
      }
      out.add((global, values));
    }
  }
  return out;
}

/// A 20 minute ride at 1 Hz: 200 W, 90 rpm, 30 km/h, 140 bpm, with a
/// 60 s pause after 10 minutes.
RideRecording sampleRide({int? ftp = 250}) {
  var now = DateTime.utc(2026, 12, 18, 18, 0, 0);
  final rec = RideRecorder(clock: () => now)..start();
  for (var i = 0; i < 1200; i++) {
    if (i == 600) {
      rec.pause();
      now = now.add(const Duration(seconds: 60));
      rec.resume();
    }
    rec.addSample(
      powerWatts: 200,
      cadenceRpm: 90,
      speedKmh: 30,
      heartRateBpm: 140,
    );
    now = now.add(const Duration(seconds: 1));
  }
  return rec.finish(name: 'Sweet Spot 2x10', ftpWatts: ftp);
}

Uint8List encodeSample() => FitEncoder.encode(sampleRide());
