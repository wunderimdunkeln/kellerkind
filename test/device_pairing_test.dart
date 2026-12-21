import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kellerkind/ble/device_manager.dart';
import 'package:kellerkind/ble/uuids.dart';
import 'package:kellerkind/ui/devices_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:universal_ble/universal_ble.dart';

/// A radio with devices that can be switched on and off.
class FakeBle extends UniversalBlePlatform {
  final Map<String, (String, String)> on = {}; // id -> (name, service)
  final Set<String> failing = {};
  final Set<String> linked = {};
  final List<String> connects = [];
  AvailabilityState radio = AvailabilityState.poweredOn;
  bool scanningNow = false;

  /// Every switched-on, unconnected device advertises once.
  void advertise() {
    if (!scanningNow) return;
    on.forEach((id, d) {
      if (linked.contains(id)) return;
      updateScanResult(BleDevice(deviceId: id, name: d.$1, services: [d.$2]));
    });
  }

  @override
  Future<AvailabilityState> getBluetoothAvailabilityState() async => radio;
  @override
  Future<void> startScan({
    ScanFilter? scanFilter,
    PlatformConfig? platformConfig,
  }) async => scanningNow = true;
  @override
  Future<void> stopScan() async => scanningNow = false;
  @override
  Future<bool> isScanning() async => scanningNow;

  @override
  Future<void> connect(
    String deviceId, {
    Duration? connectionTimeout,
    bool autoConnect = false,
    ConnectionPlatformConfig? platformConfig,
  }) async {
    connects.add(deviceId);
    final ok = on.containsKey(deviceId) && !failing.contains(deviceId);
    if (ok) linked.add(deviceId);
    updateConnection(deviceId, ok, ok ? null : 'unreachable');
  }

  @override
  Future<void> disconnect(String deviceId) async {
    linked.remove(deviceId);
    updateConnection(deviceId, false);
  }

  @override
  Future<BleConnectionState> getConnectionState(String deviceId) async =>
      linked.contains(deviceId)
      ? BleConnectionState.connected
      : BleConnectionState.disconnected;

  @override
  Future<List<BleService>> discoverServices(
    String deviceId,
    bool withDescriptors, {
    DiscoverServicesPlatformConfig? platformConfig,
  }) async {
    BleService service(
      String uuid,
      Map<String, List<CharacteristicProperty>> characteristics,
    ) => BleService(uuid, [
      for (final c in characteristics.entries)
        BleCharacteristic.withMetaData(
          deviceId: deviceId,
          serviceId: uuid,
          uuid: c.key,
          properties: c.value,
          descriptors: [],
        ),
    ]);
    return [
      service(BleUuids.fitnessMachine, {
        BleUuids.indoorBikeData: [CharacteristicProperty.notify],
        BleUuids.fitnessMachineControlPoint: [
          CharacteristicProperty.write,
          CharacteristicProperty.indicate,
        ],
      }),
      service(BleUuids.heartRate, {
        BleUuids.heartRateMeasurement: [CharacteristicProperty.notify],
      }),
    ];
  }

  @override
  Future<List<BleDevice>> getSystemDevices(List<String>? withServices) async =>
      [];

  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();

  @override
  Future<void> writeValue(
    String deviceId,
    String service,
    String characteristic,
    Uint8List value,
    BleOutputProperty bleOutputProperty,
  ) async {}
}

const kickrId = 'aa:aa:aa:aa:aa:aa';
const strapId = 'bb:bb:bb:bb:bb:bb';
final kickr = ('KICKR 1A2B', BleUuids.fitnessMachine);
final strap = ('HRM-Pro:123456', BleUuids.heartRate);

void main() {
  late FakeBle ble;
  late DeviceManager dm;

  setUp(() {
    ble = FakeBle();
    UniversalBle.setInstance(ble);
    dm = DeviceManager();
    dm.rememberedTrainer.value = RememberedDevice(kickrId, kickr.$1);
    dm.rememberedHr.value = RememberedDevice(strapId, strap.$1);
  });

  /// Lets [time] pass with devices advertising every 100 ms.
  Future<void> run(WidgetTester t, Duration time) async {
    for (var ms = 0; ms < time.inMilliseconds; ms += 100) {
      ble.advertise();
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  /// testWidgets checks for pending timers before tearDown runs.
  Future<void> finish(WidgetTester t) async {
    dm.dispose();
    await t.pump(const Duration(minutes: 1));
  }

  testWidgets('start connects the trainer without waiting for the strap', (
    t,
  ) async {
    ble.on[kickrId] = kickr;
    dm.autoConnect();
    expect(dm.trainerState, LinkState.reconnecting);
    await run(t, const Duration(seconds: 2));
    expect(dm.trainerState, LinkState.connected);
    expect(dm.hrState, LinkState.reconnecting);

    // Strap put on two minutes later.
    await run(t, const Duration(minutes: 2));
    ble.on[strapId] = strap;
    await run(t, const Duration(seconds: 12));
    expect(dm.hrState, LinkState.connected);
    expect(ble.connects, [kickrId, strapId]);
    await finish(t);
  });

  testWidgets('a radio that is not ready yet does not delay the start', (
    t,
  ) async {
    ble.on[kickrId] = kickr;
    ble.radio = AvailabilityState.unknown;
    dm.autoConnect();
    await run(t, const Duration(seconds: 30));
    expect(dm.trainerState, LinkState.reconnecting);
    ble.radio = AvailabilityState.poweredOn;
    ble.updateAvailability(AvailabilityState.poweredOn);
    await run(t, const Duration(seconds: 1));
    expect(dm.trainerState, LinkState.connected);
    await finish(t);
  });

  testWidgets('search hides paired devices and keeps connecting them', (
    t,
  ) async {
    ble.on['cc:cc:cc:cc:cc:cc'] = ('Tacx 9999', BleUuids.fitnessMachine);
    dm.autoConnect();
    await run(t, const Duration(seconds: 1));
    dm.startScan();
    await run(t, const Duration(seconds: 15));
    expect(dm.scanning, isTrue);
    expect(dm.foundDevices.map((d) => d.name), ['Tacx 9999']);

    ble.on[kickrId] = kickr;
    ble.on[strapId] = strap;
    await run(t, const Duration(seconds: 15));
    expect(dm.trainerState, LinkState.connected);
    expect(dm.hrState, LinkState.connected);
    expect(dm.scanning, isTrue, reason: 'the search goes on');
    expect(ble.scanningNow, isTrue);
    expect(dm.foundDevices.map((d) => d.name), ['Tacx 9999']);

    dm.stopScan();
    await run(t, const Duration(seconds: 1));
    expect(ble.scanningNow, isFalse);
    await finish(t);
  });

  testWidgets('disconnected by hand stays off until asked', (t) async {
    ble.on[kickrId] = kickr;
    dm.autoConnect();
    await run(t, const Duration(seconds: 2));
    dm.disconnectTrainer();
    await run(t, const Duration(seconds: 40));
    expect(dm.trainerState, LinkState.disconnected);
    dm.startScan();
    await run(t, const Duration(seconds: 2));
    expect(dm.foundDevices, isEmpty);

    dm.connectRemembered(DeviceRole.trainer);
    await run(t, const Duration(seconds: 15));
    expect(dm.trainerState, LinkState.connected);

    dm.forget(DeviceRole.trainer);
    await run(t, const Duration(seconds: 2));
    expect(dm.foundDevices.single.name, kickr.$1);
    await finish(t);
  });

  testWidgets('a failed attempt is retried and does not block the strap', (
    t,
  ) async {
    ble.on[kickrId] = kickr;
    ble.on[strapId] = strap;
    ble.failing.add(kickrId);
    dm.autoConnect();
    await run(t, const Duration(seconds: 2));
    expect(dm.hrState, LinkState.connected);
    expect(dm.trainerState, LinkState.reconnecting);
    ble.failing.clear();
    await run(t, const Duration(seconds: 12));
    expect(dm.trainerState, LinkState.connected);
    await finish(t);
  });

  testWidgets('devices page: paired device is only in its own row', (t) async {
    ble.on[kickrId] = kickr;
    dm.autoConnect();
    await t.pumpWidget(MaterialApp(home: DevicesScreen(manager: dm)));
    await run(t, const Duration(seconds: 2));
    dm.startScan();
    await run(t, const Duration(seconds: 2));
    expect(find.text('Verbunden: KICKR 1A2B'), findsOneWidget);
    expect(find.text('KICKR 1A2B'), findsNothing);
    await finish(t);
  });

  test('a new address is recognised by the serial number in the name', () {
    const r = RememberedDevice('AA', 'KICKR 1A2B');
    expect(r.matches('aa', null), isTrue);
    expect(r.matches('CC', 'KICKR 1A2B'), isTrue);
    expect(r.matches('CC', 'KICKR 9F00'), isFalse);
    const plain = RememberedDevice('AA', 'HRM-Pro');
    expect(plain.matches('CC', 'HRM-Pro'), isFalse);
  });
}
