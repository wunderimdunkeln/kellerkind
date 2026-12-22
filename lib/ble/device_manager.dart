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

  /// Names such as "KICKR 1A2B" or "HRM-Pro:123456" end in a serial number
  /// and identify one device.
  static final _serial = RegExp(r'(?=[0-9A-F]*[0-9])[0-9A-F]{4,}$');

  /// Whether a scan result is this device. The address decides; a name with
  /// a serial number also counts, in case the device changed its address.
  bool matches(String otherId, String? otherName) =>
      otherId.toLowerCase() == id.toLowerCase() ||
      (otherName == name && name != id && _serial.hasMatch(name));

  @override
  bool operator ==(Object other) =>
      other is RememberedDevice && other.id == id && other.name == name;

  @override
  int get hashCode => Object.hash(id, name);
}

/// Wait before reconnect attempt [attempt] (0 = first): quick at first,
/// then every 10 s for as long as the device is wanted. Kept short, so a
/// trainer switched on after the app is found soon.
Duration reconnectDelay(int attempt) {
  const steps = [1, 1, 2, 2, 3, 5, 5, 10];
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
/// retried by itself until it is back. Disconnecting by hand pauses that
/// until the next start or [connectRemembered]; only [forget] drops the
/// device for good.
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
  StreamSubscription<AvailabilityState>? _availabilitySub;

  /// The rider's own search; reconnect rounds scan without setting this.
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

  /// Set while a round waits for a remembered device to show up.
  Completer<FoundDevice?>? _sighting;
  Set<DeviceRole> _tried = {};

  /// Disconnected by hand: remembered, but not connected by itself.
  final Set<DeviceRole> _paused = {};
  bool _disposed = false;
  final List<StreamSubscription<dynamic>> _trainerSubs = [];
  final List<StreamSubscription<dynamic>> _hrSubs = [];

  bool get scanning => _scanning;

  /// Search results without the remembered devices: those have their own
  /// row and are connected from there or by themselves.
  List<FoundDevice> get foundDevices =>
      _found.values.where((f) => !_isKnown(f)).toList()
        ..sort((a, b) => a.name.compareTo(b.name));

  bool _isKnown(FoundDevice f) {
    final current = f.role == DeviceRole.trainer ? _trainer : _hrStrap;
    if (current?.deviceId == f.device.deviceId) return true;
    return remembered(f.role)?.matches(f.device.deviceId, f.device.name) ??
        false;
  }

  RememberedDevice? remembered(DeviceRole role) => switch (role) {
    DeviceRole.trainer => rememberedTrainer.value,
    DeviceRole.heartRate => rememberedHr.value,
  };

  LinkState stateOf(DeviceRole role) => switch (role) {
    DeviceRole.trainer => trainerState,
    DeviceRole.heartRate => hrState,
  };

  void _setState(DeviceRole role, LinkState state) {
    switch (role) {
      case DeviceRole.trainer:
        trainerState = state;
      case DeviceRole.heartRate:
        hrState = state;
    }
  }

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
      _scanning = true;
      // A running reconnect round scans already and keeps the scan going.
      if (!_reconnecting) await _startRadioScan();
    } catch (e) {
      _scanning = false;
      lastError = 'Suche fehlgeschlagen: $e';
    }
    notifyListeners();
    connectNow();
  }

  Future<void> stopScan() async {
    _scanning = false;
    notifyListeners();
    if (!_reconnecting) await _stopRadioScan();
  }

  /// Starting again while a scan runs is fine and also revives a scan
  /// Windows ended itself (Bluetooth switched off and on).
  Future<void> _startRadioScan() async {
    _scanSub ??= UniversalBle.scanStream.listen(_onScanResult);
    await UniversalBle.startScan(
      scanFilter: ScanFilter(
        withServices: [BleUuids.fitnessMachine, BleUuids.heartRate],
      ),
    );
  }

  Future<void> _stopRadioScan() async {
    _scanSub?.cancel();
    _scanSub = null;
    try {
      await UniversalBle.stopScan();
    } catch (_) {
      // Bluetooth went off: nothing left to stop.
    }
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
    final found = FoundDevice(device, role);
    if (_scanning) {
      // The name can arrive after the first packet.
      final changed = _found[device.deviceId]?.name != found.name;
      _found[device.deviceId] = found;
      if (changed) notifyListeners();
    }
    final sighting = _sighting;
    if (sighting != null &&
        !sighting.isCompleted &&
        _wants(role) &&
        !_tried.contains(role) &&
        remembered(role)!.matches(device.deviceId, device.name)) {
      sighting.complete(found);
    }
  }

  Future<void> connect(FoundDevice found) async {
    _paused.remove(found.role);
    _scanning = false;
    // Ends the search of a running reconnect round.
    _endSighting();
    await _stopRadioScan();
    await _connect(found);
    // Picks up whichever remembered device is still missing.
    connectNow();
  }

  Future<void> _connect(FoundDevice found, {bool reconnect = false}) =>
      switch (found.role) {
        DeviceRole.trainer => _connectTrainer(
          found.device,
          reconnect: reconnect,
        ),
        DeviceRole.heartRate => _connectHeartRate(
          found.device,
          reconnect: reconnect,
        ),
      };

  void _endSighting() {
    final s = _sighting;
    if (s != null && !s.isCompleted) s.complete(null);
  }

  /// Connects the remembered trainer and strap. Call once on app start;
  /// devices that are not switched on yet are picked up later.
  void autoConnect() {
    // Windows reports the radio a moment after the start; also covers
    // Bluetooth being switched on later.
    _availabilitySub ??= UniversalBle.availabilityStream.listen((state) {
      if (state == AvailabilityState.poweredOn) connectNow();
    });
    for (final role in DeviceRole.values) {
      if (_wants(role)) _setState(role, LinkState.reconnecting);
    }
    if (_wantsAny) {
      notifyListeners();
      connectNow();
    }
  }

  /// Searches for missing remembered devices right away instead of after
  /// the current waiting time.
  void connectNow() {
    if (!_wantsAny) return;
    _reconnectAttempt = 0;
    _scheduleReconnect(Duration.zero);
  }

  /// Connects a remembered device again after disconnecting it by hand.
  void connectRemembered(DeviceRole role) {
    _paused.remove(role);
    if (!_wants(role)) return;
    lastError = null;
    _setState(role, LinkState.reconnecting);
    notifyListeners();
    connectNow();
  }

  bool _wants(DeviceRole role) =>
      remembered(role) != null &&
      !_paused.contains(role) &&
      stateOf(role) != LinkState.connected &&
      stateOf(role) != LinkState.connecting;

  bool get _wantsAny => DeviceRole.values.any(_wants);

  bool get _connecting =>
      trainerState == LinkState.connecting || hrState == LinkState.connecting;

  void _scheduleReconnect(Duration delay) {
    if (_disposed) return;
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(delay, _reconnectRound);
  }

  /// One round: search briefly for the remembered devices (Windows only
  /// connects to devices it has seen recently) and connect each one as
  /// soon as it turns up, then try again later for whatever is missing.
  /// Shares the radio scan with the rider's own search.
  Future<void> _reconnectRound() async {
    if (_disposed || _reconnecting) return;
    if (!_wantsAny) {
      _reconnectAttempt = 0;
      return;
    }
    // The rider is connecting a device by hand.
    if (_connecting) {
      _scheduleReconnect(reconnectDelay(0));
      return;
    }
    _reconnecting = true;
    _tried = {};
    try {
      final state = await UniversalBle.getBluetoothAvailabilityState();
      if (state == AvailabilityState.poweredOn) {
        while (!_disposed &&
            !_connecting &&
            DeviceRole.values.any((r) => _wants(r) && !_tried.contains(r))) {
          final found = await _searchRemembered();
          if (found == null) break;
          _tried.add(found.role);
          // Disconnected or connected by hand in the meantime.
          if (!_wants(found.role)) continue;
          await _connect(found, reconnect: true);
        }
      }
    } catch (_) {
      // Bluetooth off or busy: the next round tries again.
    } finally {
      _reconnecting = false;
    }
    if (_disposed) return;
    if (_scanning) {
      // Connecting paused the rider's search.
      try {
        await _startRadioScan();
      } catch (e) {
        _scanning = false;
        lastError = 'Suche fehlgeschlagen: $e';
        notifyListeners();
      }
    }
    if (_wantsAny) {
      _scheduleReconnect(reconnectDelay(_reconnectAttempt++));
    } else {
      _reconnectAttempt = 0;
    }
  }

  /// The first remembered device that shows up, or null. The radio scan is
  /// off when this returns.
  Future<FoundDevice?> _searchRemembered() async {
    final sighting = _sighting = Completer<FoundDevice?>();
    try {
      await _startRadioScan();
      final found = await sighting.future.timeout(
        reconnectScan,
        onTimeout: () => null,
      );
      if (found != null) return found;
    } finally {
      _sighting = null;
      await _stopRadioScan();
    }
    return _connectedInWindows();
  }

  /// A device that already has a link to this computer does not advertise,
  /// so no scan finds it.
  Future<FoundDevice?> _connectedInWindows() async {
    try {
      for (final d in await UniversalBle.getSystemDevices()) {
        for (final role in DeviceRole.values) {
          if (_wants(role) &&
              !_tried.contains(role) &&
              remembered(role)!.matches(d.deviceId, d.name)) {
            return FoundDevice(d, role);
          }
        }
      }
    } catch (_) {
      // Only a fallback.
    }
    return null;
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
      if (!identical(_trainer, device)) return;

      trainerState = LinkState.connected;
      if (reconnect) lastError = null;
      rememberedTrainer.value = RememberedDevice(
        device.deviceId,
        (device.name?.isNotEmpty ?? false) ? device.name! : device.deviceId,
      );
      notifyListeners();
    } catch (e) {
      // Disconnected or replaced by hand while connecting.
      if (!identical(_trainer, device)) return;
      _teardownTrainer();
      if (reconnect) {
        lastError =
            'Trainer gefunden, aber die Verbindung ist fehlgeschlagen. '
            'Nächster Versuch folgt. ($e)';
        trainerState = LinkState.reconnecting;
      } else {
        lastError = 'Trainer-Verbindung fehlgeschlagen: $e';
        trainerState = LinkState.disconnected;
        _trainer = null;
        _paused.add(DeviceRole.trainer);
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
      if (!identical(_hrStrap, device)) return;
      hrState = LinkState.connected;
      if (reconnect) lastError = null;
      rememberedHr.value = RememberedDevice(
        device.deviceId,
        (device.name?.isNotEmpty ?? false) ? device.name! : device.deviceId,
      );
    } catch (e) {
      if (!identical(_hrStrap, device)) return;
      _teardownHr();
      if (reconnect) {
        lastError =
            'Pulsgurt gefunden, aber die Verbindung ist '
            'fehlgeschlagen. Nächster Versuch folgt. ($e)';
        hrState = LinkState.reconnecting;
      } else {
        lastError = 'Pulsgurt-Verbindung fehlgeschlagen: $e';
        hrState = LinkState.disconnected;
        _hrStrap = null;
        _paused.add(DeviceRole.heartRate);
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

  /// Disconnects by hand: the trainer stays remembered and is connected
  /// again on the next start or with [connectRemembered].
  Future<void> disconnectTrainer() async {
    _teardownTrainer();
    _paused.add(DeviceRole.trainer);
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

  /// Disconnects by hand, like [disconnectTrainer].
  Future<void> disconnectHeartRate() async {
    _teardownHr();
    _paused.add(DeviceRole.heartRate);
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

  /// Disconnects and forgets a device; the search lists it again.
  Future<void> forget(DeviceRole role) async {
    switch (role) {
      case DeviceRole.trainer:
        rememberedTrainer.value = null;
        await disconnectTrainer();
      case DeviceRole.heartRate:
        rememberedHr.value = null;
        await disconnectHeartRate();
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
    _endSighting();
    _scanSub?.cancel();
    _availabilitySub?.cancel();
    _cancel(_trainerSubs);
    _cancel(_hrSubs);
    super.dispose();
  }
}
