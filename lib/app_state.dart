import 'package:material_ui/material_ui.dart';

import 'ble/device_manager.dart';
import 'workouts/workout_library.dart';

/// App-wide objects, created once in main().
class AppState {
  AppState({DeviceManager? devices, this._bundle})
    : devices = devices ?? DeviceManager();

  final DeviceManager devices;
  final AssetBundle? _bundle;

  /// Loaded on first use, i.e. once the first screen builds. Loading in the
  /// constructor ran before the Flutter binding existed in release builds
  /// ("Null check operator used on a null value").
  late final Future<WorkoutLibrary> library = WorkoutLibrary.load(_bundle);

  /// Functional Threshold Power in watts. Kept in memory until profiles
  /// arrive in step 3.
  final ValueNotifier<int> ftp = ValueNotifier(200);
}
