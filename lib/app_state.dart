import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'account/account_service.dart';
import 'account/rider_profile.dart';
import 'ble/device_manager.dart';
import 'coach/history.dart';
import 'overlay/overlay_window.dart';
import 'workouts/workout_library.dart';

/// App-wide objects, created once in main().
class AppState {
  /// Without [dataDir] nothing is saved to disk (tests).
  AppState({
    DeviceManager? devices,
    OverlayWindow? overlayWindow,
    this._bundle,
    Directory? dataDir,
    AccountService? account,
  }) : devices = devices ?? DeviceManager(),
       overlay = OverlayController(overlayWindow ?? defaultOverlayWindow()) {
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

  /// Compact always-on-top mode for riding with a video behind the app.
  final OverlayController overlay;
  final AssetBundle? _bundle;

  /// Loaded on first use, i.e. once the first screen builds. Loading in the
  /// constructor ran before the Flutter binding existed in release builds
  /// ("Null check operator used on a null value").
  late final Future<WorkoutLibrary> library = WorkoutLibrary.load(_bundle);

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
