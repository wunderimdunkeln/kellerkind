import 'package:flutter_test/flutter_test.dart';
import 'package:kellerkind/ble/ftms.dart';
import 'package:kellerkind/ble/heart_rate.dart';

void main() {
  group('IndoorBikeData.parse', () {
    test('reads speed, cadence and power (typical Kickr packet)', () {
      // flags 0x0044: speed present (bit0=0), cadence (bit2), power (bit6)
      final raw = [
        0x44, 0x00, //
        0xC4, 0x09, // 2500 -> 25.00 km/h
        0xB4, 0x00, // 180 -> 90 rpm
        0xC8, 0x00, // 200 W
      ];
      final d = IndoorBikeData.parse(raw);
      expect(d.speedKmh, 25.0);
      expect(d.cadenceRpm, 90.0);
      expect(d.powerWatts, 200);
      expect(d.heartRateBpm, isNull);
    });

    test('skips optional fields before power and reads heart rate', () {
      // flags: bit0 (no speed), bit4 distance, bit5 resistance,
      // bit6 power, bit8 energy, bit9 heart rate = 0x0371
      final raw = [
        0x71, 0x03, //
        0x10, 0x27, 0x00, // distance (3 bytes)
        0x05, 0x00, // resistance
        0x2C, 0x01, // 300 W
        0x01, 0x00, 0x02, 0x00, 0x03, // energy (5 bytes)
        0x8C, // 140 bpm
      ];
      final d = IndoorBikeData.parse(raw);
      expect(d.speedKmh, isNull);
      expect(d.cadenceRpm, isNull);
      expect(d.powerWatts, 300);
      expect(d.heartRateBpm, 140);
    });

    test('tolerates truncated packets', () {
      expect(IndoorBikeData.parse([0x44]).powerWatts, isNull);
      expect(IndoorBikeData.parse([0x44, 0x00, 0xC4]).speedKmh, isNull);
    });
  });

  group('FtmsCommands', () {
    test('setTargetPower encodes sint16 little endian', () {
      expect(FtmsCommands.setTargetPower(250), [0x05, 0xFA, 0x00]);
      expect(FtmsCommands.setTargetPower(300), [0x05, 0x2C, 0x01]);
    });

    test('setTargetPower clamps negatives', () {
      expect(FtmsCommands.setTargetPower(-10), [0x05, 0x00, 0x00]);
    });

    test('road simulation: grade in 0.01 %, also downhill', () {
      expect(
        FtmsCommands.simulation(gradePercent: 6.5, crr: 0.005, windKgM: 0.216),
        [0x11, 0, 0, 0x8A, 0x02, 50, 22],
      );
      expect(
        FtmsCommands.simulation(gradePercent: -5, crr: 0.005, windKgM: 0.2),
        [0x11, 0, 0, 0x0C, 0xFE, 50, 20],
      );
      expect(FtmsCommands.flatRoad(), [0x11, 0, 0, 0, 0, 40, 51]);
    });

    test('control and start op codes', () {
      expect(FtmsCommands.requestControl(), [0x00]);
      expect(FtmsCommands.startOrResume(), [0x07]);
    });
  });

  group('FtmsResponse.parse', () {
    test('success response', () {
      final r = FtmsResponse.parse([0x80, 0x00, 0x01])!;
      expect(r.requestOpCode, 0x00);
      expect(r.isSuccess, isTrue);
    });

    test('control not permitted', () {
      final r = FtmsResponse.parse([0x80, 0x05, 0x05])!;
      expect(r.isSuccess, isFalse);
    });

    test('ignores non-response packets', () {
      expect(FtmsResponse.parse([0x05, 0x00]), isNull);
    });
  });

  group('parseHeartRate', () {
    test('uint8 format', () => expect(parseHeartRate([0x00, 72]), 72));
    test(
      'uint16 format',
      () => expect(parseHeartRate([0x01, 0x2C, 0x01]), 300),
    );
    test('empty', () => expect(parseHeartRate([]), isNull));
  });
}
