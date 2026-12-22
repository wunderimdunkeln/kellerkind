import 'dart:typed_data';

import 'ride_recording.dart';

/// Encodes a [RideRecording] as a FIT activity file (Garmin FIT protocol).
///
/// Only the messages Strava, Garmin Connect, TrainingPeaks and intervals.icu
/// need are written: file_id, events, one record per sample, one lap, one
/// session (sport cycling / indoor_cycling) and the activity message.
class FitEncoder {
  FitEncoder._();

  /// Seconds between the Unix epoch and the FIT epoch (1989-12-31 00:00 UTC).
  static const fitEpochOffset = 631065600;

  static int fitTimestamp(DateTime t) =>
      t.toUtc().millisecondsSinceEpoch ~/ 1000 - fitEpochOffset;

  static Uint8List encode(RideRecording ride) {
    final w = _FitWriter();
    final s = ride.summary;
    final start = fitTimestamp(ride.start);
    final end = fitTimestamp(ride.end);
    final elapsedMs = ride.elapsed.inMilliseconds;
    final timerMs = ride.timerTime.inMilliseconds;
    final distanceCm = (ride.distanceMeters * 100).round();

    // file_id
    w.define(0, 0, const [
      _F(0, 1, _enum), // type
      _F(1, 2, _uint16), // manufacturer
      _F(2, 2, _uint16), // product
      _F(3, 4, _uint32z), // serial_number
      _F(4, 4, _uint32), // time_created
    ]);
    w.data(0, [4 /* activity */, 255 /* development */, 1, 1, start]);

    // event (local 1)
    const eventFields = [
      _F(253, 4, _uint32), // timestamp
      _F(0, 1, _enum), // event
      _F(1, 1, _enum), // event_type
      _F(4, 1, _uint8), // event_group
    ];
    w.define(1, 21, eventFields);
    void timerEvent(DateTime t, int type) =>
        w.data(1, [fitTimestamp(t), 0 /* timer */, type, 0]);
    const timerStart = 0, stopAll = 4;

    timerEvent(ride.start, timerStart);

    // record (local 2)
    final hasAltitude = ride.samples.any((s) => s.altitudeMeters != null);
    w.define(2, 20, [
      const _F(253, 4, _uint32), // timestamp
      const _F(5, 4, _uint32), // distance, 1/100 m
      const _F(6, 2, _uint16), // speed, 1/1000 m/s
      const _F(7, 2, _uint16), // power
      const _F(3, 1, _uint8), // heart_rate
      const _F(4, 1, _uint8), // cadence
      if (hasAltitude) const _F(2, 2, _uint16), // altitude, 1/5 m from -500 m
    ]);

    var pauseIndex = 0;
    for (final sample in ride.samples) {
      while (pauseIndex < ride.pauses.length &&
          !ride.pauses[pauseIndex].start.isAfter(sample.time)) {
        timerEvent(ride.pauses[pauseIndex].start, stopAll);
        timerEvent(ride.pauses[pauseIndex].end, timerStart);
        pauseIndex++;
      }
      w.data(2, [
        fitTimestamp(sample.time),
        (sample.distanceMeters * 100).round(),
        _opt(sample.speedKmh, (v) => (v / 3.6 * 1000).round()),
        sample.powerWatts,
        sample.heartRateBpm,
        _opt(sample.cadenceRpm, (v) => v.round()),
        if (hasAltitude)
          _opt(sample.altitudeMeters, (v) => ((v + 500) * 5).round()),
      ]);
    }
    for (; pauseIndex < ride.pauses.length; pauseIndex++) {
      final p = ride.pauses[pauseIndex];
      timerEvent(p.start, stopAll);
      if (p.end.isBefore(ride.end)) timerEvent(p.end, timerStart);
    }
    timerEvent(ride.end, stopAll);

    final avgSpeed = _opt(s.avgSpeedKmh, (v) => (v / 3.6 * 1000).round());
    final maxSpeed = _opt(s.maxSpeedKmh, (v) => (v / 3.6 * 1000).round());

    // lap (local 3)
    w.define(3, 19, const [
      _F(253, 4, _uint32), // timestamp
      _F(2, 4, _uint32), // start_time
      _F(7, 4, _uint32), // total_elapsed_time, ms
      _F(8, 4, _uint32), // total_timer_time, ms
      _F(9, 4, _uint32), // total_distance, cm
      _F(254, 2, _uint16), // message_index
      _F(11, 2, _uint16), // total_calories
      _F(13, 2, _uint16), // avg_speed
      _F(14, 2, _uint16), // max_speed
      _F(19, 2, _uint16), // avg_power
      _F(20, 2, _uint16), // max_power
      _F(0, 1, _enum), // event
      _F(1, 1, _enum), // event_type
      _F(15, 1, _uint8), // avg_heart_rate
      _F(16, 1, _uint8), // max_heart_rate
      _F(17, 1, _uint8), // avg_cadence
      _F(18, 1, _uint8), // max_cadence
      _F(25, 1, _enum), // sport
      _F(39, 1, _enum), // sub_sport
    ]);
    w.data(3, [
      end,
      start,
      elapsedMs,
      timerMs,
      distanceCm,
      0,
      s.calories,
      avgSpeed,
      maxSpeed,
      s.avgPower,
      s.maxPower,
      9, // lap
      1, // stop
      s.avgHeartRate,
      s.maxHeartRate,
      s.avgCadence,
      s.maxCadence,
      2, // cycling
      6, // indoor_cycling
    ]);

    // session (local 4)
    w.define(4, 18, const [
      _F(253, 4, _uint32), // timestamp
      _F(2, 4, _uint32), // start_time
      _F(7, 4, _uint32), // total_elapsed_time
      _F(8, 4, _uint32), // total_timer_time
      _F(9, 4, _uint32), // total_distance
      _F(254, 2, _uint16), // message_index
      _F(11, 2, _uint16), // total_calories
      _F(14, 2, _uint16), // avg_speed
      _F(15, 2, _uint16), // max_speed
      _F(20, 2, _uint16), // avg_power
      _F(21, 2, _uint16), // max_power
      _F(25, 2, _uint16), // first_lap_index
      _F(26, 2, _uint16), // num_laps
      _F(34, 2, _uint16), // normalized_power
      _F(35, 2, _uint16), // training_stress_score, 1/10
      _F(36, 2, _uint16), // intensity_factor, 1/1000
      _F(45, 2, _uint16), // threshold_power
      _F(0, 1, _enum), // event
      _F(1, 1, _enum), // event_type
      _F(5, 1, _enum), // sport
      _F(6, 1, _enum), // sub_sport
      _F(16, 1, _uint8), // avg_heart_rate
      _F(17, 1, _uint8), // max_heart_rate
      _F(18, 1, _uint8), // avg_cadence
      _F(19, 1, _uint8), // max_cadence
      _F(28, 1, _enum), // trigger
    ]);
    w.data(4, [
      end,
      start,
      elapsedMs,
      timerMs,
      distanceCm,
      0,
      s.calories,
      avgSpeed,
      maxSpeed,
      s.avgPower,
      s.maxPower,
      0,
      1,
      s.normalizedPower,
      _opt(s.tss, (v) => (v * 10).round()),
      _opt(s.intensityFactor, (v) => (v * 1000).round()),
      ride.ftpWatts,
      8, // session
      1, // stop
      2, // cycling
      6, // indoor_cycling
      s.avgHeartRate,
      s.maxHeartRate,
      s.avgCadence,
      s.maxCadence,
      0, // activity_end
    ]);

    // activity (local 5)
    final localOffset = ride.end.timeZoneOffset.inSeconds;
    w.define(5, 34, const [
      _F(253, 4, _uint32), // timestamp
      _F(0, 4, _uint32), // total_timer_time, ms
      _F(5, 4, _uint32), // local_timestamp
      _F(1, 2, _uint16), // num_sessions
      _F(2, 1, _enum), // type: manual
      _F(3, 1, _enum), // event: activity
      _F(4, 1, _enum), // event_type: stop
    ]);
    w.data(5, [end, timerMs, end + localOffset, 1, 0, 26, 1]);

    return w.finish();
  }

  static int? _opt<T>(T? v, int Function(T) f) => v == null ? null : f(v);
}

// FIT base types.
const _enum = 0x00;
const _uint8 = 0x02;
const _uint16 = 0x84;
const _uint32 = 0x86;
const _uint32z = 0x8C;

class _F {
  const _F(this.num, this.size, this.type);
  final int num;
  final int size;
  final int type;

  /// Value FIT uses for "no data".
  int get invalid => switch (type) {
    _uint32z => 0,
    _ => (1 << (size * 8)) - 1,
  };
}

class _FitWriter {
  final BytesBuilder _body = BytesBuilder();
  final Map<int, List<_F>> _defs = {};

  void define(int local, int global, List<_F> fields) {
    _defs[local] = fields;
    final b = ByteData(6 + fields.length * 3);
    b.setUint8(0, 0x40 | local);
    b.setUint8(1, 0); // reserved
    b.setUint8(2, 0); // little endian
    b.setUint16(3, global, Endian.little);
    b.setUint8(5, fields.length);
    for (var i = 0; i < fields.length; i++) {
      b.setUint8(6 + i * 3, fields[i].num);
      b.setUint8(7 + i * 3, fields[i].size);
      b.setUint8(8 + i * 3, fields[i].type);
    }
    _body.add(b.buffer.asUint8List());
  }

  void data(int local, List<int?> values) {
    final fields = _defs[local]!;
    assert(values.length == fields.length);
    final size = fields.fold<int>(0, (a, f) => a + f.size);
    final b = ByteData(1 + size);
    b.setUint8(0, local);
    var o = 1;
    for (var i = 0; i < fields.length; i++) {
      final f = fields[i];
      final max = f.invalid == 0 ? (1 << (f.size * 8)) - 1 : f.invalid - 1;
      var v = values[i];
      // Out-of-range values are written as invalid rather than wrapped.
      if (v == null || v < 0 || v > max) v = f.invalid;
      switch (f.size) {
        case 1:
          b.setUint8(o, v);
        case 2:
          b.setUint16(o, v, Endian.little);
        case 4:
          b.setUint32(o, v, Endian.little);
      }
      o += f.size;
    }
    _body.add(b.buffer.asUint8List());
  }

  Uint8List finish() {
    final body = _body.takeBytes();
    final header = ByteData(14);
    header.setUint8(0, 14);
    header.setUint8(1, 0x20); // protocol 2.0
    header.setUint16(2, 2132, Endian.little); // profile 21.32
    header.setUint32(4, body.length, Endian.little);
    header.setUint8(8, 0x2E); // ".FIT"
    header.setUint8(9, 0x46);
    header.setUint8(10, 0x49);
    header.setUint8(11, 0x54);
    final h = header.buffer.asUint8List();
    header.setUint16(12, fitCrc(h.sublist(0, 12)), Endian.little);

    final out = BytesBuilder()
      ..add(h)
      ..add(body);
    final all = out.takeBytes();
    final crc = fitCrc(all);
    return Uint8List.fromList([...all, crc & 0xFF, crc >> 8]);
  }
}

const _crcTable = [
  0x0000, 0xCC01, 0xD801, 0x1400, 0xF001, 0x3C00, 0x2800, 0xE401, //
  0xA001, 0x6C00, 0x7800, 0xB401, 0x5000, 0x9C01, 0x8801, 0x4400,
];

/// CRC-16 as defined by the FIT SDK.
int fitCrc(List<int> bytes, [int crc = 0]) {
  for (final byte in bytes) {
    var tmp = _crcTable[crc & 0xF];
    crc = (crc >> 4) & 0x0FFF;
    crc = crc ^ tmp ^ _crcTable[byte & 0xF];
    tmp = _crcTable[crc & 0xF];
    crc = (crc >> 4) & 0x0FFF;
    crc = crc ^ tmp ^ _crcTable[(byte >> 4) & 0xF];
  }
  return crc;
}
