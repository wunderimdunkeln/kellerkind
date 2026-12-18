/// Bluetooth SIG UUIDs used by the app, in full 128-bit lower-case form.
library;

String _sig(String short) => '0000$short-0000-1000-8000-00805f9b34fb';

class BleUuids {
  BleUuids._();

  /// Fitness Machine Service (smart trainers such as the Wahoo Kickr).
  static final fitnessMachine = _sig('1826');
  static final indoorBikeData = _sig('2ad2');
  static final fitnessMachineControlPoint = _sig('2ad9');
  static final fitnessMachineStatus = _sig('2ada');

  /// Heart Rate Service (chest straps such as the Garmin HRM Pro).
  static final heartRate = _sig('180d');
  static final heartRateMeasurement = _sig('2a37');
}
