import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kellerkind/ble/device_manager.dart';
import 'package:kellerkind/settings/app_settings.dart';

void main() {
  late DateTime now;
  late DeviceManager dm;

  setUp(() {
    now = DateTime(2026, 12, 19, 10);
    dm = DeviceManager(clock: () => now);
  });

  tearDown(() => dm.dispose());

  test('values older than staleAfter read as null', () {
    dm.handleBikeData(power: 200, cadence: 90, speed: 30);
    dm.handleHeartRate(140);
    expect(dm.metrics.power, 200);
    expect(dm.metrics.heartRate, 140);

    now = now.add(const Duration(seconds: 2));
    dm.handleHeartRate(141);
    now = now.add(const Duration(seconds: 2));
    // Trainer silent for 4 s, strap for 2 s.
    expect(dm.metrics.power, isNull);
    expect(dm.metrics.cadence, isNull);
    expect(dm.metrics.speed, isNull);
    expect(dm.metrics.heartRate, 141);

    dm.handleBikeData(power: 210);
    expect(dm.metrics.power, 210);
    expect(dm.metrics.cadence, 90, reason: 'fields not in a packet stay');
  });

  test('lost trainer clears its values at once', () {
    dm.trainerState = LinkState.connected;
    dm.hrState = LinkState.connected;
    dm.handleBikeData(power: 200, cadence: 90);
    dm.handleHeartRate(140);
    dm.handleTrainerLost();
    expect(dm.metrics.power, isNull);
    expect(dm.metrics.cadence, isNull);
    expect(dm.metrics.heartRate, 140);
    expect(dm.trainerReady, isFalse);
    // Not remembered: nothing to reconnect to.
    expect(dm.trainerState, LinkState.disconnected);
  });

  test('lost remembered trainer is reconnected', () {
    dm.rememberedTrainer.value = const RememberedDevice('AA', 'KICKR');
    dm.trainerState = LinkState.connected;
    dm.handleTrainerLost();
    expect(dm.trainerState, LinkState.reconnecting);
    expect(dm.trainerName, 'KICKR');
    expect(dm.lastError, contains('Trainer'));
  });

  test('lost strap clears heart rate, trainer values stay', () {
    dm.hrState = LinkState.connected;
    dm.handleBikeData(power: 200);
    dm.handleHeartRate(140);
    dm.handleHrLost();
    expect(dm.metrics.heartRate, isNull);
    expect(dm.metrics.power, 200);
  });

  test('trainer heart rate is used only without a strap', () {
    dm.handleBikeData(power: 100, heartRate: 120);
    expect(dm.metrics.heartRate, 120);
    dm.hrState = LinkState.connected;
    dm.handleHeartRate(130);
    dm.handleBikeData(power: 100, heartRate: 99);
    expect(dm.metrics.heartRate, 130);
  });

  test('disconnecting by hand keeps the device, forgetting drops it', () async {
    dm.rememberedTrainer.value = const RememberedDevice('AA', 'KICKR');
    dm.rememberedHr.value = const RememberedDevice('BB', 'HRM-Pro');
    await dm.disconnectTrainer();
    await dm.disconnectHeartRate();
    expect(dm.rememberedTrainer.value, isNotNull);
    expect(dm.rememberedHr.value, isNotNull);
    expect(dm.trainerState, LinkState.disconnected);
    await dm.forget(DeviceRole.trainer);
    await dm.forget(DeviceRole.heartRate);
    expect(dm.rememberedTrainer.value, isNull);
    expect(dm.rememberedHr.value, isNull);
  });

  test('reconnect delays grow and stay at 10 s', () {
    expect(reconnectDelay(0), const Duration(seconds: 1));
    expect(reconnectDelay(4), const Duration(seconds: 3));
    expect(reconnectDelay(50), const Duration(seconds: 10));
  });

  test('remembered devices survive a restart via settings', () async {
    final dir = await Directory.systemTemp.createTemp('kk-devices');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/settings.json');
    final a = AppSettings(file: file);
    a.trainerDevice.value = const RememberedDevice('AA', 'KICKR');
    a.hrDevice.value = const RememberedDevice('BB', 'HRM-Pro');
    await Future<void>.delayed(const Duration(milliseconds: 50));

    final b = AppSettings(file: file);
    await b.load();
    expect(b.trainerDevice.value, const RememberedDevice('AA', 'KICKR'));
    expect(b.hrDevice.value, const RememberedDevice('BB', 'HRM-Pro'));
    expect(RememberedDevice.fromJson({'id': ''}), isNull);
    expect(RememberedDevice.fromJson(null), isNull);
  });
}
