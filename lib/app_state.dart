import 'package:material_ui/material_ui.dart';

import 'ble/device_manager.dart';
import 'workouts/workout_library.dart';

/// App-wide objects, created once in main().
class AppState {
  AppState({DeviceManager? devices})
    : devices = devices ?? DeviceManager(),
      library = WorkoutLibrary.load();

  final DeviceManager devices;
  final Future<WorkoutLibrary> library;

  /// Functional Threshold Power in watts. Kept in memory until profiles
  /// arrive in step 3.
  final ValueNotifier<int> ftp = ValueNotifier(200);
}
