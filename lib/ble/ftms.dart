import 'dart:typed_data';

/// One decoded Indoor Bike Data notification (FTMS characteristic 0x2AD2).
///
/// Only fields the trainer actually sent are non-null.
class IndoorBikeData {
  const IndoorBikeData({
    this.speedKmh,
    this.cadenceRpm,
    this.powerWatts,
    this.heartRateBpm,
  });

  final double? speedKmh;
  final double? cadenceRpm;
  final int? powerWatts;
  final int? heartRateBpm;

  /// Decodes a raw notification as defined in the FTMS specification,
  /// section 4.9. Fields are walked in spec order so later fields are
  /// read from the right offset whatever the trainer includes.
  static IndoorBikeData parse(List<int> raw) {
    final bytes = Uint8List.fromList(raw);
    if (bytes.length < 2) return const IndoorBikeData();
    final data = ByteData.sublistView(bytes);
    final flags = data.getUint16(0, Endian.little);
    var offset = 2;

    bool has(int bit) => flags & (1 << bit) != 0;
    bool fits(int size) => offset + size <= bytes.length;

    double? speed;
    double? cadence;
    int? power;
    int? heartRate;

    // Bit 0 "More Data" is inverted: 0 means Instantaneous Speed is present.
    if (!has(0) && fits(2)) {
      speed = data.getUint16(offset, Endian.little) / 100.0;
      offset += 2;
    }
    if (has(1)) offset += 2; // Average Speed
    if (has(2) && fits(2)) {
      cadence = data.getUint16(offset, Endian.little) / 2.0;
      offset += 2;
    }
    if (has(3)) offset += 2; // Average Cadence
    if (has(4)) offset += 3; // Total Distance
    if (has(5)) offset += 2; // Resistance Level
    if (has(6) && fits(2)) {
      power = data.getInt16(offset, Endian.little);
      offset += 2;
    }
    if (has(7)) offset += 2; // Average Power
    if (has(8)) offset += 5; // Expended Energy (total, per hour, per minute)
    if (has(9) && fits(1)) {
      heartRate = data.getUint8(offset);
      offset += 1;
    }

    return IndoorBikeData(
      speedKmh: speed,
      cadenceRpm: cadence,
      powerWatts: power,
      heartRateBpm: heartRate,
    );
  }
}

/// Op codes of the Fitness Machine Control Point (0x2AD9).
class FtmsOpCode {
  FtmsOpCode._();
  static const requestControl = 0x00;
  static const reset = 0x01;
  static const setTargetPower = 0x05;
  static const setIndoorBikeSimulation = 0x11;
  static const startOrResume = 0x07;
  static const stopOrPause = 0x08;
  static const responseCode = 0x80;
}

/// Builds Control Point commands.
class FtmsCommands {
  FtmsCommands._();

  static Uint8List requestControl() =>
      Uint8List.fromList([FtmsOpCode.requestControl]);

  static Uint8List startOrResume() =>
      Uint8List.fromList([FtmsOpCode.startOrResume]);

  /// ERG mode: the trainer holds [watts] regardless of cadence.
  static Uint8List setTargetPower(int watts) {
    final clamped = watts.clamp(0, 2000);
    final data = ByteData(3)
      ..setUint8(0, FtmsOpCode.setTargetPower)
      ..setInt16(1, clamped, Endian.little);
    return data.buffer.asUint8List();
  }

  /// Leaves ERG mode: flat road simulation, so resistance follows speed and
  /// gear like riding outside. Used for free-ride segments.
  static Uint8List flatRoad() =>
      simulation(gradePercent: 0, crr: 0.004, windKgM: 0.51);

  /// Simulates a road of [gradePercent] with rolling resistance [crr] and
  /// wind resistance [windKgM] (½·air density·CdA).
  static Uint8List simulation({
    required double gradePercent,
    required double crr,
    required double windKgM,
  }) {
    final data = ByteData(7)
      ..setUint8(0, FtmsOpCode.setIndoorBikeSimulation)
      ..setInt16(1, 0, Endian.little) // wind speed, 0.001 m/s
      ..setInt16(
        3,
        (gradePercent * 100).round().clamp(-4000, 4000),
        Endian.little,
      ) // grade, 0.01 %
      ..setUint8(5, (crr * 10000).round().clamp(0, 254)) // 0.0001
      ..setUint8(6, (windKgM * 100).round().clamp(0, 254)); // 0.01 kg/m
    return data.buffer.asUint8List();
  }
}

/// A decoded Control Point indication: the trainer's answer to a command.
class FtmsResponse {
  const FtmsResponse(this.requestOpCode, this.resultCode);

  final int requestOpCode;
  final int resultCode;

  bool get isSuccess => resultCode == 0x01;

  static FtmsResponse? parse(List<int> raw) {
    if (raw.length < 3 || raw[0] != FtmsOpCode.responseCode) return null;
    return FtmsResponse(raw[1], raw[2]);
  }
}
