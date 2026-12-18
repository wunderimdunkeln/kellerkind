/// What the workout player needs from a trainer. Implemented by
/// DeviceManager, and by fakes in tests.
abstract interface class TrainerTarget {
  bool get trainerReady;

  /// ERG mode at [watts].
  Future<void> setTargetPower(int watts);

  /// No power target, the rider controls resistance by gear and cadence.
  Future<void> setFreeRide();
}
