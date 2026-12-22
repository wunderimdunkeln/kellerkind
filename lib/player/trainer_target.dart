/// What the workout player needs from a trainer. Implemented by
/// DeviceManager, and by fakes in tests.
abstract interface class TrainerTarget {
  bool get trainerReady;

  /// ERG mode at [watts].
  Future<void> setTargetPower(int watts);

  /// No power target, the rider controls resistance by gear and cadence.
  Future<void> setFreeRide();
}

/// A trainer that can also simulate a road, for riding routes.
abstract interface class GradeTarget implements TrainerTarget {
  /// Resistance as on a road of [percent] grade; it follows speed and gear.
  Future<void> setGrade(
    double percent, {
    required double crr,
    required double windKgM,
  });
}
