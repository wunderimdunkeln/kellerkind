import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../ble/device_manager.dart';
import '../ui/routes/rider/route_camera.dart';
import '../ui/routes/scene_theme.dart';
import '../ui/training/hud_layout.dart';

/// App preferences of this computer (not synced to the account), kept as
/// `settings.json` in the app-support folder.
///
/// Add a new preference as a [ValueNotifier] plus a line in [toJson] and
/// [_apply]; every change is saved right away.
class AppSettings {
  AppSettings({this.file}) {
    for (final n in _all) {
      n.addListener(_changed);
    }
    hud.saveRequests.addListener(_changed);
  }

  /// Null keeps everything in memory (tests).
  final File? file;

  /// Look for a new version on start and offer it in the corner.
  final ValueNotifier<bool> autoUpdateCheck = ValueNotifier(true);

  /// Overlay mode shows the windows behind the app between the tiles, and
  /// clicks there go through to them (e.g. a video player).
  final ValueNotifier<bool> overlayTransparent = ValueNotifier(true);

  /// Trainer and chest strap the app connects to by itself.
  final ValueNotifier<RememberedDevice?> trainerDevice = ValueNotifier(null);
  final ValueNotifier<RememberedDevice?> hrDevice = ValueNotifier(null);

  /// How much of a route's grade the trainer simulates, 0..1.
  final ValueNotifier<double> routeTrainerEffect = ValueNotifier(1);

  /// The look of the drawn road, chosen before a ride.
  final ValueNotifier<RouteTheme> routeTheme = ValueNotifier(RouteTheme.clear);

  /// Riding a route with the rider's eyes or from behind.
  final ValueNotifier<RouteCamera> routeCamera = ValueNotifier(
    RouteCamera.firstPerson,
  );

  /// Positions, size and opacity of the training overlay tiles.
  final HudLayout hud = HudLayout();

  late final List<ValueNotifier<Object?>> _all = [
    autoUpdateCheck,
    overlayTransparent,
    trainerDevice,
    hrDevice,
    routeTrainerEffect,
    routeTheme,
    routeCamera,
  ];
  bool _loading = false;

  Map<String, dynamic> toJson() => {
    'autoUpdateCheck': autoUpdateCheck.value,
    'overlayTransparent': overlayTransparent.value,
    'trainerDevice': trainerDevice.value?.toJson(),
    'hrDevice': hrDevice.value?.toJson(),
    'routeTrainerEffect': routeTrainerEffect.value,
    'routeTheme': routeTheme.value.name,
    'routeCamera': routeCamera.value.name,
    'hud': hud.toJson(),
  };

  void _apply(Map<String, dynamic> j) {
    final auto = j['autoUpdateCheck'];
    if (auto is bool) autoUpdateCheck.value = auto;
    final transparent = j['overlayTransparent'];
    if (transparent is bool) overlayTransparent.value = transparent;
    trainerDevice.value = RememberedDevice.fromJson(j['trainerDevice']);
    hrDevice.value = RememberedDevice.fromJson(j['hrDevice']);
    final effect = j['routeTrainerEffect'];
    if (effect is num) {
      routeTrainerEffect.value = effect.toDouble().clamp(0.0, 1.0);
    }
    routeTheme.value = RouteTheme.byName(j['routeTheme']) ?? routeTheme.value;
    routeCamera.value =
        RouteCamera.byName(j['routeCamera']) ?? routeCamera.value;
    hud.applyJson(j['hud']);
  }

  /// Reads the file; a missing or broken file keeps the defaults.
  Future<void> load() async {
    final f = file;
    if (f == null || !await f.exists()) return;
    try {
      _loading = true;
      _apply(jsonDecode(await f.readAsString()) as Map<String, dynamic>);
    } on Object {
      // Corrupt file: keep defaults, it is overwritten on the next change.
    } finally {
      _loading = false;
    }
  }

  void _changed() {
    if (_loading) return;
    unawaited(_save());
  }

  Future<void> _saving = Future.value();
  bool _saveQueued = false;

  /// Completes once every change so far is on disk.
  Future<void> get saved => _saving;

  /// One write after the other: trainer and strap connect moments apart,
  /// and overlapping writes could leave a broken file, which [load] drops
  /// together with the paired devices.
  /// Changes made while a write waits its turn go into that write.
  Future<void> _save() {
    if (_saveQueued) return _saving;
    _saveQueued = true;
    return _saving = _saving.then((_) {
      _saveQueued = false;
      return _write();
    });
  }

  Future<void> _write() async {
    final f = file;
    if (f == null) return;
    try {
      await f.parent.create(recursive: true);
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(jsonEncode(toJson()), flush: true);
      await tmp.rename(f.path);
    } on Object {
      // Not fatal: the setting still applies until the app closes.
    }
  }
}
