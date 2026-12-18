import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:universal_ble/universal_ble.dart';

import 'ftms.dart';
import 'heart_rate.dart';
import 'uuids.dart';
import '../player/trainer_target.dart';

enum DeviceRole { trainer, heartRate }

enum LinkState { disconnected, connecting, connected }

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
class DeviceManager extends ChangeNotifier implements TrainerTarget {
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

  LiveMetrics metrics = const LiveMetrics();
  final List<StreamSubscription<dynamic>> _trainerSubs = [];
  final List<StreamSubscription<dynamic>> _hrSubs = [];

  bool get scanning => _scanning;
  List<FoundDevice> get foundDevices =>
      _found.values.toList()..sort((a, b) => a.name.compareTo(b.name));
  String? get trainerName => _trainer?.name;
  String? get hrName => _hrStrap?.name;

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

  Future<void> _connectTrainer(BleDevice device) async {
    await disconnectTrainer();
    _trainer = device;
    trainerState = LinkState.connecting;
    lastError = null;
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

      trainerState = LinkState.connected;
      notifyListeners();

      // ERG mode needs control of the trainer, then a start.
      await cp.write(FtmsCommands.requestControl());
      await cp.write(FtmsCommands.startOrResume());
    } catch (e) {
      lastError = 'Trainer-Verbindung fehlgeschlagen: $e';
      await disconnectTrainer();
    }
  }

  Future<void> _connectHeartRate(BleDevice device) async {
    await disconnectHeartRate();
    _hrStrap = device;
    hrState = LinkState.connecting;
    lastError = null;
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
          metrics = metrics.copyWith(heartRate: bpm);
          notifyListeners();
        }),
      );
      await hrm.notifications.subscribe();
      _hrSubs.add(
        device.connectionStream.listen((connected) {
          if (!connected) _onHrLost();
        }),
      );
      hrState = LinkState.connected;
    } catch (e) {
      lastError = 'Pulsgurt-Verbindung fehlgeschlagen: $e';
      await disconnectHeartRate();
      return;
    }
    notifyListeners();
  }

  void _onBikeData(List<int> bytes) {
    final d = IndoorBikeData.parse(bytes);
    metrics = LiveMetrics(
      power: d.powerWatts ?? metrics.power,
      cadence: d.cadenceRpm ?? metrics.cadence,
      speed: d.speedKmh ?? metrics.speed,
      // A chest strap wins over the trainer's own heart-rate field.
      heartRate: hrState == LinkState.connected
          ? metrics.heartRate
          : d.heartRateBpm ?? metrics.heartRate,
    );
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

  void _onTrainerLost() {
    _cancel(_trainerSubs);
    trainerState = LinkState.disconnected;
    _controlPoint = null;
    hasControl = false;
    lastError = 'Verbindung zum Trainer verloren.';
    notifyListeners();
  }

  void _onHrLost() {
    _cancel(_hrSubs);
    hrState = LinkState.disconnected;
    lastError = 'Verbindung zum Pulsgurt verloren.';
    notifyListeners();
  }

  Future<void> disconnectTrainer() async {
    _cancel(_trainerSubs);
    final t = _trainer;
    _trainer = null;
    _controlPoint = null;
    hasControl = false;
    targetPower = null;
    trainerState = LinkState.disconnected;
    metrics = LiveMetrics(heartRate: metrics.heartRate);
    notifyListeners();
    if (t != null) {
      try {
        await t.disconnect();
      } catch (_) {}
    }
  }

  Future<void> disconnectHeartRate() async {
    _cancel(_hrSubs);
    final h = _hrStrap;
    _hrStrap = null;
    hrState = LinkState.disconnected;
    metrics = LiveMetrics(
      power: metrics.power,
      cadence: metrics.cadence,
      speed: metrics.speed,
    );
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
    _scanSub?.cancel();
    _cancel(_trainerSubs);
    _cancel(_hrSubs);
    super.dispose();
  }
}
