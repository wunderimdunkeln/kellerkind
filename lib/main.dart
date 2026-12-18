import 'package:material_ui/material_ui.dart';

import 'ble/device_manager.dart';
import 'theme/kellerkind_theme.dart';
import 'ui/devices_screen.dart';

void main() {
  runApp(KellerkindApp(manager: DeviceManager()));
}

class KellerkindApp extends StatelessWidget {
  const KellerkindApp({super.key, required this.manager});

  final DeviceManager manager;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Kellerkind',
      debugShowCheckedModeBanner: false,
      theme: kellerkindTheme(),
      home: DevicesScreen(manager: manager),
    );
  }
}
