import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'account/account_service.dart';
import 'account/rider_profile.dart';
import 'ble/device_manager.dart';
import 'builder/custom_workouts.dart';
import 'coach/coach_store.dart';
import 'coach/history.dart';
import 'coach/speed_from_strava.dart';
import 'export/speed_profile.dart';
import 'export/strava/secure_token_store.dart';
import 'export/strava/strava_client.dart';
import 'export/strava/strava_config.dart';
import 'export/strava/strava_token.dart';
import 'export/strava_exporter.dart';
import 'overlay/overlay_window.dart';
import 'recovery/close_guard.dart';
import 'recovery/ride_checkpoint.dart';
import 'routes/environment/environment_loader.dart';
import 'routes/route_store.dart';
import 'settings/app_settings.dart';
import 'update/update_controller.dart';
import 'workouts/workout_library.dart';

/// App-wide objects, created once in main().
class AppState {
  /// Without [dataDir] nothing is saved to disk (tests).
  AppState({
    this._devices,
    OverlayWindow? overlayWindow,
    this._bundle,
    this.dataDir,
    AccountService? account,
    AppSettings? settings,
    UpdateController? updates,
    StravaExporter? strava,
    CloseGuard? closeGuard,
    EnvironmentSource? environmentSource,
  }) : environmentSource =
           environmentSource ?? (dataDir == null ? null : EnvironmentSource()),
       settings =
           settings ??
           AppSettings(
             file: dataDir == null
                 ? null
                 : File('${dataDir.path}/settings.json'),
           ),
       _overlayWindow = overlayWindow ?? defaultOverlayWindow(),
       updates = updates ?? UpdateController(),
       closeGuard = closeGuard ?? defaultCloseGuard(),
       rides = dataDir == null
           ? null
           : RideStore(Directory('${dataDir.path}/rides')),
       customWorkouts = CustomWorkouts(
         file: dataDir == null
             ? null
             : File('${dataDir.path}/custom_workouts.json'),
       ),
       strava =
           strava ??
           StravaExporter(
             StravaClient(
               config: StravaConfig.fromEnvironment,
               // Same key as StravaExporter.forProfile('default').
               tokenStore: dataDir == null
                   ? MemoryTokenStore()
                   : SecureTokenStore(
                       key: 'strava_default',
                       legacyFile: File('${dataDir.path}/strava_default.json'),
                     ),
             ),
           ) {
    final dir = dataDir;
    this.account =
        account ??
        AccountService(
          ftp: ftp,
          history: history,
          weightKg: weightKg,
          sessions: dir == null
              ? null
              : FileSessionStore(File('${dir.path}/account.json')),
          localFile: dir == null
              ? null
              : RiderProfileFile(File('${dir.path}/profile.json')),
        );
  }

  final DeviceManager? _devices;

  /// Trainer and strap; remembers them in [settings].
  late final DeviceManager devices =
      _devices ??
      DeviceManager(
        rememberedTrainer: settings.trainerDevice,
        rememberedHr: settings.hrDevice,
      );

  final OverlayWindow _overlayWindow;

  /// Full-screen always-on-top mode for riding with a video behind the app.
  late final OverlayController overlay = OverlayController(
    _overlayWindow,
    transparent: settings.overlayTransparent,
  );

  /// App-support folder (Windows: %APPDATA%\\…\\kellerkind), null in tests.
  final Directory? dataDir;

  /// Checkpoint of the running ride and FIT files of finished rides;
  /// null in tests.
  final RideStore? rides;

  /// Asks before the window closes mid-ride.
  final CloseGuard closeGuard;

  /// Preferences of this computer (settings screen).
  final AppSettings settings;

  /// Update check, shared by the corner notice and the settings screen.
  final UpdateController updates;

  /// Strava connection of the local profile.
  final StravaExporter strava;

  /// Strava routes opened in the last days, for riding them indoors.
  late final RouteStore routes = RouteStore(
    dataDir == null ? null : Directory('${dataDir!.path}/routes'),
  );

  /// Map data for the surroundings of a route; null in tests.
  final EnvironmentSource? environmentSource;
  final AssetBundle? _bundle;

  /// Loaded on first use, i.e. once the first screen builds. Loading in the
  /// constructor ran before the Flutter binding existed in release builds
  /// ("Null check operator used on a null value").
  late final Future<WorkoutLibrary> library = WorkoutLibrary.load(_bundle);

  /// Workouts built by the rider and generated ones they completed, kept on
  /// this computer. Not part of [library]: the coach suggests only the
  /// generated ones again and calibrates with none of them.
  final CustomWorkouts customWorkouts;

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

  /// Speed on a flat road per watt, fitted from the Strava rides (see
  /// `coach/speed_from_strava.dart`). Standard values until loaded.
  final ValueNotifier<SpeedProfile> speedProfile = ValueNotifier(
    SpeedProfile.standard(),
  );

  /// Loads what is saved on disk. Call once before the first frame.
  Future<void> loadLocal() async {
    await settings.load();
    await customWorkouts.load();
    await strava.refresh();
    await refreshSpeedProfile();
    weightKg.addListener(refreshSpeedProfile);
  }

  /// Recomputes [speedProfile] from the Strava rides cached in coach.json
  /// (the coach screen keeps them up to date) and the body weight.
  Future<void> refreshSpeedProfile() async {
    final dir = dataDir;
    final store = dir == null
        ? CoachStore()
        : await CoachStore.load(File('${dir.path}/coach.json'));
    speedProfile.value = speedProfileFromStrava(
      store.activities,
      riderKg: weightKg.value,
    );
  }
}
