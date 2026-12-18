import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'account/account_service.dart';
import 'account/rider_profile.dart';
import 'ble/device_manager.dart';
import 'coach/history.dart';
import 'workouts/workout_library.dart';

/// App-wide objects, created once in main().
class AppState {
  /// Without [dataDir] nothing is saved to disk (tests).
  AppState({
    DeviceManager? devices,
    Directory? dataDir,
    AccountService? account,
  }) : devices = devices ?? DeviceManager(),
       library = WorkoutLibrary.load() {
    this.account =
        account ??
        AccountService(
          ftp: ftp,
          history: history,
          weightKg: weightKg,
          sessions: dataDir == null
              ? null
              : FileSessionStore(File('${dataDir.path}/account.json')),
          localFile: dataDir == null
              ? null
              : RiderProfileFile(File('${dataDir.path}/profile.json')),
        );
  }

  final DeviceManager devices;
  final Future<WorkoutLibrary> library;

  /// Functional Threshold Power in watts. Saved locally and, when signed
  /// in, in the shared mybrevet account.
  final ValueNotifier<int> ftp = ValueNotifier(200);

  /// Completed rides, for the coach. Synced like [ftp].
  final ValueNotifier<TrainingHistory> history = ValueNotifier(
    TrainingHistory(const []),
  );

  /// Body weight from mybrevet (read only), null if unknown.
  final ValueNotifier<double?> weightKg = ValueNotifier(null);

  /// Login with the mybrevet account and profile sync.
  late final AccountService account;
}
