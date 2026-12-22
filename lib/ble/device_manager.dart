import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:universal_ble/universal_ble.dart';

import 'ftms.dart';
import 'heart_rate.dart';
import 'uuids.dart';
import '../player/trainer_target.dart';

enum DeviceRole { trainer, heartRate }

enum LinkState { disconnected, connecting, connected, reconnecting }

/// A device the app connects to again by itself: on start and after the
/// link drops. Saved in the settings.
class RememberedDevice {
  const RememberedDevice(this.id, this.name);
  final String id;
  final String name;

  Map<String, dynamic> toJson() => {'id': id, 'name': name};

  static RememberedDevice? fromJson(Object? j) {
    if (j is! Map) return null;
    final id = j['id'];
    final name = j['name'];
    if (id is! String || id.isEmpty) return null;
    return RememberedDevice(id, name is String ? name : id);
  }

  @override
  bool operator ==(Object other) =>
      other is RememberedDevice && other.id == id && other.name == name;

  @override
  int get hashCode => Object.hash(id, name);
}

/// Wait before reconnect attempt [attempt] (0 = first): quick at first,
/// then every 30 s for as long as the device is wanted.
Duration reconnectDelay(int attempt) {
  const steps = [1, 2, 5, 10, 20, 30];
  return Duration(seconds: steps[attempt.clamp(0, steps.length - 1)]);
}

/// A device the user can pick, found by scanning.
class FoundDevice {
  FoundDevice(this.device, this.role);
  final BleDevice device;
  final DeviceRole role;
  String get name =>
      (device.name?.isNotEmpty ?? false) ? device.name! : device.deviceId;
}

/// Live values shown in the UI and later used by the workout player.
class LiveMetrics {
  const LiveMetrics({this.power, this.cadence, this.speed, this.heartRate});
  final int? power;
  final double? cadence;
  final double? speed;
  final int? heartRate;

  LiveMetrics copyWith({
    int? power,
    double? cadence,
    double? speed,
    int? heartRate,
  }) => LiveMetrics(
    power: power ?? this.power,
    cadence: cadence ?? this.cadence,
    speed: speed ?? this.speed,
    heartRate: heartRate ?? this.heartRate,
  );
}

/// Scans for, connects to and talks to the smart trainer (FTMS) and the
/// heart-rate strap. One trainer and one strap at a time.
///
/// Connected devices are remembered in [rememberedTrainer] and
/// [rememberedHr]. [autoConnect] connects them on start; a dropped link is
/// retried by itself until it is back or the rider disconnects by hand.
/// Values a device stopped sending for [staleAfter] read as null, so a
/// lost link never shows (or records) frozen numbers.
class DeviceManager extends ChangeNotifier implements GradeTarget {
  DeviceManager({
    ValueNotifier<RememberedDevice?>? rememberedTrainer,
    ValueNotifier<RememberedDevice?>? rememberedHr,
    DateTime Function()? clock,
  }) : rememberedTrainer = rememberedTrainer ?? ValueNotifier(null),
       rememberedHr = rememberedHr ?? ValueNotifier(null),
       _now = clock ?? DateTime.now;

  /// Trainer and strap to connect by themselves.
  final ValueNotifier<RememberedDevice?> rememberedTrainer;
  final ValueNotifier<RememberedDevice?> rememberedHr;

  final DateTime Function() _now;

  /// A value older than this counts as missing.
  static const staleAfter = Duration(seconds: 3);

  /// How long one search for remembered devices runs.
  static const reconnectScan = Duration(seconds: 10);

  final Map<String, FoundDevice> _found = {};
  StreamSubscription<BleDevice>? _scanSub;
  bool _scanning = false;
  String? lastError;

  BleDevice? _trainer;
  BleDevice? _hrStrap;
  LinkState trainerState = LinkState.disconnected;
  LinkState hrState = LinkState.disconnected;
  BleCharacteristic? _controlPoint;
  bool hasControl = false;
  int? targetPower;

  LiveMetrics _metrics = const LiveMetrics();
  DateTime? _bikeAt;
  DateTime? _hrAt;

  /// Latest values; anything not updated within [staleAfter] is null.
  LiveMetrics get metrics {
    final now = _now();
    bool fresh(DateTime? t) => t != null && now.difference(t) <= staleAfter;
    final bike = fresh(_bikeAt);
    final hr = fresh(_hrAt);
    if (bike && hr) return _metrics;
    return LiveMetrics(
      power: bike ? _metrics.power : null,
      cadence: bike ? _metrics.cadence : null,
      speed: bike ? _metrics.speed : null,
      heartRate: hr ? _metrics.heartRate : null,
    );
  }

  Timer? _reconnectTimer;
  int _reconnectAttempt = 0;
  bool _reconnecting = false;
  bool _disposed = false;
  final List<StreamSubscription<dynamic>> _trainerSubs = [];
  final List<StreamSubscription<dynamic>> _hrSubs = [];

  bool get scanning => _scanning;
  List<FoundDevice> get foundDevices =>
      _found.values.toList()..sort((a, b) => a.name.compareTo(b.name));
  String? get trainerName => _trainer?.name ?? rememberedTrainer.value?.name;
  String? get hrName => _hrStrap?.name ?? rememberedHr.value?.name;

  Future<void> startScan() async {
    lastError = null;
    try {
      await UniversalBle.requestPermissions();
      final state = await UniversalBle.getBluetoothAvailabilityState();
      if (state != AvailabilityState.poweredOn) {
        lastError = 'Bluetooth ist aus oder nicht verfügbar ($state).';
        notifyListeners();
        return;
      }
      _found.clear();
      _scanSub?.cancel();
      _scanSub = UniversalBle.scanStream.listen(_onScanResult);
      await UniversalBle.startScan(
        scanFilter: ScanFilter(
          withServices: [BleUuids.fitnessMachine, BleUuids.heartRate],
        ),
      );
      _scanning = true;
    } catch (e) {
      lastError = 'Suche fehlgeschlagen: $e';
    }
    notifyListeners();
  }

  Future<void> stopScan() async {
    await UniversalBle.stopScan();
    await _scanSub?.cancel();
    _scanSub = null;
    _scanning = false;
    notifyListeners();
  }

  void _onScanResult(BleDevice device) {
    final services = device.services.map((s) => s.toLowerCase());
    DeviceRole? role;
    if (services.contains(BleUuids.fitnessMachine)) {
      role = DeviceRole.trainer;
    } else if (services.contains(BleUuids.heartRate)) {
      role = DeviceRole.heartRate;
    }
    if (role == null) return;
    final isNew = !_found.containsKey(device.deviceId);
    _found[device.deviceId] = FoundDevice(device, role);
    if (isNew) notifyListeners();
  }

  Future<void> connect(FoundDevice found) async {
    if (_scanning) await stopScan();
    switch (found.role) {
      case DeviceRole.trainer:
        await _connectTrainer(found.device);
      case DeviceRole.heartRate:
        await _connectHeartRate(found.device);
    }
  }

  /// Connects the remembered trainer and strap. Call once on app start;
  /// devices that are not switched on yet are picked up later.
  void autoConnect() {
    if (_wantsTrainer) trainerState = LinkState.reconnecting;
    if (_wantsHr) hrState = LinkState.reconnecting;
    if (_wantsTrainer || _wantsHr) {
      notifyListeners();
      _scheduleReconnect(Duration.zero);
    }
  }

  bool get _wantsTrainer =>
      rememberedTrainer.value != null &&
      trainerState != LinkState.connected &&
      trainerState != LinkState.connecting;

  bool get _wantsHr =>
      rememberedHr.value != null &&
      hrState != LinkState.connected &&
      hrState != LinkState.connecting;

  void _scheduleReconnect(Duration delay) {
    if (_disposed) return;
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(delay, _reconnectRound);
  }

  /// One round: search briefly for the remembered devices (Windows only
  /// connects to devices it has seen recently), connect what turns up,
  /// then try again later for whatever is still missing.
  Future<void> _reconnectRound() async {
    if (_disposed || _reconnecting) return;
    if (!_wantsTrainer && !_wantsHr) {
      _reconnectAttempt = 0;
      return;
    }
    // The rider is searching by hand; try again once that is done.
    if (_scanning) {
      _scheduleReconnect(reconnectDelay(_reconnectAttempt));
      return;
    }
    _reconnecting = true;
    try {
      final found = await _searchRemembered();
      final t = rememberedTrainer.value;
      if (_wantsTrainer && t != null && found.containsKey(t.id)) {
        await _connectTrainer(found[t.id]!, reconnect: true);
      }
      final h = rememberedHr.value;
      if (_wantsHr && h != null && found.containsKey(h.id)) {
        await _connectHeartRate(found[h.id]!, reconnect: true);
      }
    } catch (_) {
      // Bluetooth off or busy: the next round tries again.
    } finally {
      _reconnecting = false;
    }
    if (_wantsTrainer || _wantsHr) {
      _scheduleReconnect(reconnectDelay(_reconnectAttempt++));
    } else {
      _reconnectAttempt = 0;
    }
  }

  Future<Map<String, BleDevice>> _searchRemembered() async {
    final ids = {
      if (_wantsTrainer) rememberedTrainer.value!.id,
      if (_wantsHr) rememberedHr.value!.id,
    };
    final found = <String, BleDevice>{};
    if (ids.isEmpty) return found;
    final state = await UniversalBle.getBluetoothAvailabilityState();
    if (state != AvailabilityState.poweredOn) return found;
    final done = Completer<void>();
    final sub = UniversalBle.scanStream.listen((d) {
      if (!ids.contains(d.deviceId)) return;
      found[d.deviceId] = d;
      if (found.length == ids.length && !done.isCompleted) done.complete();
    });
    try {
      await UniversalBle.startScan(
        scanFilter: ScanFilter(
          withServices: [BleUuids.fitnessMachine, BleUuids.heartRate],
        ),
      );
      await done.future.timeout(reconnectScan, onTimeout: () {});
    } finally {
      await sub.cancel();
      try {
        await UniversalBle.stopScan();
      } catch (_) {}
    }
    return found;
  }

  Future<void> _connectTrainer(
    BleDevice device, {
    bool reconnect = false,
  }) async {
    final old = _trainer;
    _teardownTrainer();
    if (old != null && old.deviceId != device.deviceId) {
      try {
        await old.disconnect();
      } catch (_) {}
    }
    _trainer = device;
    trainerState = LinkState.connecting;
    if (!reconnect) lastError = null;
    notifyListeners();
    try {
      await device.connect(timeout: const Duration(seconds: 15));
      await device.discoverServices();

      final bikeData = await device.getCharacteristic(
        BleUuids.indoorBikeData,
        service: BleUuids.fitnessMachine,
      );
      _trainerSubs.add(bikeData.onValueReceived.listen(_onBikeData));
      await bikeData.notifications.subscribe();

      final cp = await device.getCharacteristic(
        BleUuids.fitnessMachineControlPoint,
        service: BleUuids.fitnessMachine,
      );
      _trainerSubs.add(cp.onValueReceived.listen(_onControlResponse));
      await cp.indications.subscribe();
      _controlPoint = cp;

      _trainerSubs.add(
        device.connectionStream.listen((connected) {
          if (!connected) _onTrainerLost();
        }),
      );

      // ERG mode needs control of the trainer, then a start. Done before
      // reporting "connected", so the workout player's first target
      // after a reconnect is not lost ahead of the control request.
      await cp.write(FtmsCommands.requestControl());
      await cp.write(FtmsCommands.startOrResume());

      trainerState = LinkState.connected;
      if (reconnect) lastError = null;
      rememberedTrainer.value = RememberedDevice(
        device.deviceId,
        (device.name?.isNotEmpty ?? false) ? device.name! : device.deviceId,
      );
      notifyListeners();
    } catch (e) {
      _teardownTrainer();
      if (reconnect) {
        trainerState = LinkState.reconnecting;
      } else {
        lastError = 'Trainer-Verbindung fehlgeschlagen: $e';
        trainerState = LinkState.disconnected;
        _trainer = null;
      }
      notifyListeners();
      try {
        await device.disconnect();
      } catch (_) {}
    }
  }

  Future<void> _connectHeartRate(
    BleDevice device, {
    bool reconnect = false,
  }) async {
    final old = _hrStrap;
    _teardownHr();
    if (old != null && old.deviceId != device.deviceId) {
      try {
        await old.disconnect();
      } catch (_) {}
    }
    _hrStrap = device;
    hrState = LinkState.connecting;
    if (!reconnect) lastError = null;
    notifyListeners();
    try {
      await device.connect(timeout: const Duration(seconds: 15));
      await device.discoverServices();
      final hrm = await device.getCharacteristic(
        BleUuids.heartRateMeasurement,
        service: BleUuids.heartRate,
      );
      _hrSubs.add(
        hrm.onValueReceived.listen((bytes) {
          final bpm = parseHeartRate(bytes);
          if (bpm == null) return;
          handleHeartRate(bpm);
        }),
      );
      await hrm.notifications.subscribe();
      _hrSubs.add(
        device.connectionStream.listen((connected) {
          if (!connected) _onHrLost();
        }),
      );
      hrState = LinkState.connected;
      if (reconnect) lastError = null;
      rememberedHr.value = RememberedDevice(
        device.deviceId,
        (device.name?.isNotEmpty ?? false) ? device.name! : device.deviceId,
      );
    } catch (e) {
      _teardownHr();
      if (reconnect) {
        hrState = LinkState.reconnecting;
      } else {
        lastError = 'Pulsgurt-Verbindung fehlgeschlagen: $e';
        hrState = LinkState.disconnected;
        _hrStrap = null;
      }
      notifyListeners();
      try {
        await device.disconnect();
      } catch (_) {}
      return;
    }
    notifyListeners();
  }

  void _onBikeData(List<int> bytes) {
    final d = IndoorBikeData.parse(bytes);
    handleBikeData(
      power: d.powerWatts,
      cadence: d.cadenceRpm,
      speed: d.speedKmh,
      heartRate: d.heartRateBpm,
    );
  }

  /// New values from the trainer. Public for tests.
  @visibleForTesting
  void handleBikeData({
    int? power,
    double? cadence,
    double? speed,
    int? heartRate,
  }) {
    final now = _now();
    final m = _metrics;
    _bikeAt = now;
    // A chest strap wins over the trainer's own heart-rate field.
    final useTrainerHr = hrState != LinkState.connected && heartRate != null;
    if (useTrainerHr) _hrAt = now;
    _metrics = LiveMetrics(
      power: power ?? m.power,
      cadence: cadence ?? m.cadence,
      speed: speed ?? m.speed,
      heartRate: useTrainerHr ? heartRate : m.heartRate,
    );
    notifyListeners();
  }

  /// New value from the chest strap. Public for tests.
  @visibleForTesting
  void handleHeartRate(int bpm) {
    _hrAt = _now();
    _metrics = _metrics.copyWith(heartRate: bpm);
    notifyListeners();
  }

  void _onControlResponse(List<int> bytes) {
    final r = FtmsResponse.parse(bytes);
    if (r == null) return;
    if (r.requestOpCode == FtmsOpCode.requestControl) {
      hasControl = r.isSuccess;
      if (!r.isSuccess) {
        lastError =
            'Trainer verweigert die Steuerung '
            '(läuft noch eine andere App, z. B. Wahoo oder Zwift?)';
      }
      notifyListeners();
    } else if (!r.isSuccess) {
      lastError =
          'Trainer-Befehl 0x${r.requestOpCode.toRadixString(16)} '
          'abgelehnt (Code ${r.resultCode}).';
      notifyListeners();
    }
  }

  @override
  bool get trainerReady => trainerState == LinkState.connected;

  @override
  Future<void> setFreeRide() async {
    final cp = _controlPoint;
    if (cp == null || trainerState != LinkState.connected) return;
    targetPower = null;
    notifyListeners();
    try {
      await cp.write(FtmsCommands.flatRoad());
    } catch (e) {
      lastError = 'Freie Fahrt konnte nicht gesetzt werden: $e';
      notifyListeners();
    }
  }

  @override
  Future<void> setGrade(
    double percent, {
    required double crr,
    required double windKgM,
  }) async {
    final cp = _controlPoint;
    if (cp == null || trainerState != LinkState.connected) return;
    targetPower = null;
    try {
      await cp.write(
        FtmsCommands.simulation(
          gradePercent: percent,
          crr: crr,
          windKgM: windKgM,
        ),
      );
    } catch (e) {
      lastError = 'Steigung konnte nicht gesetzt werden: $e';
      notifyListeners();
    }
  }

  /// Sets ERG target power. Safe to call often; the trainer smooths it.
  @override
  Future<void> setTargetPower(int watts) async {
    final cp = _controlPoint;
    if (cp == null || trainerState != LinkState.connected) return;
    targetPower = watts;
    notifyListeners();
    try {
      await cp.write(FtmsCommands.setTargetPower(watts));
    } catch (e) {
      lastError = 'Zielleistung konnte nicht gesetzt werden: $e';
      notifyListeners();
    }
  }

  /// The trainer's link dropped. Public for tests.
  @visibleForTesting
  void handleTrainerLost() {
    if (trainerState == LinkState.disconnected) return;
    _teardownTrainer();
    trainerState = rememberedTrainer.value == null
        ? LinkState.disconnected
        : LinkState.reconnecting;
    lastError = 'Verbindung zum Trainer verloren.';
    notifyListeners();
    _reconnectAttempt = 0;
    if (trainerState == LinkState.reconnecting) {
      _scheduleReconnect(reconnectDelay(0));
    }
  }

  void _onTrainerLost() => handleTrainerLost();

  /// The strap's link dropped. Public for tests.
  @visibleForTesting
  void handleHrLost() {
    if (hrState == LinkState.disconnected) return;
    _teardownHr();
    hrState = rememberedHr.value == null
        ? LinkState.disconnected
        : LinkState.reconnecting;
    lastError = 'Verbindung zum Pulsgurt verloren.';
    notifyListeners();
    _reconnectAttempt = 0;
    if (hrState == LinkState.reconnecting) {
      _scheduleReconnect(reconnectDelay(0));
    }
  }

  void _onHrLost() => handleHrLost();

  /// Drops subscriptions and values of the trainer; the device is kept
  /// so it can be connected again.
  void _teardownTrainer() {
    _cancel(_trainerSubs);
    _controlPoint = null;
    hasControl = false;
    targetPower = null;
    _bikeAt = null;
    _metrics = LiveMetrics(heartRate: _metrics.heartRate);
    if (hrState != LinkState.connected) _hrAt = null;
  }

  void _teardownHr() {
    _cancel(_hrSubs);
    _hrAt = null;
    _metrics = LiveMetrics(
      power: _metrics.power,
      cadence: _metrics.cadence,
      speed: _metrics.speed,
    );
  }

  /// Disconnects by hand: the trainer is forgotten and not connected
  /// again by itself.
  Future<void> disconnectTrainer() async {
    _teardownTrainer();
    rememberedTrainer.value = null;
    final t = _trainer;
    _trainer = null;
    trainerState = LinkState.disconnected;
    notifyListeners();
    if (t != null) {
      try {
        await t.disconnect();
      } catch (_) {}
    }
  }

  /// Disconnects by hand: the strap is forgotten.
  Future<void> disconnectHeartRate() async {
    _teardownHr();
    rememberedHr.value = null;
    final h = _hrStrap;
    _hrStrap = null;
    hrState = LinkState.disconnected;
    notifyListeners();
    if (h != null) {
      try {
        await h.disconnect();
      } catch (_) {}
    }
  }

  void _cancel(List<StreamSubscription<dynamic>> subs) {
    for (final s in subs) {
      s.cancel();
    }
    subs.clear();
  }

  @override
  void dispose() {
    _disposed = true;
    _reconnectTimer?.cancel();
    _scanSub?.cancel();
    _cancel(_trainerSubs);
    _cancel(_hrSubs);
    super.dispose();
  }
}
