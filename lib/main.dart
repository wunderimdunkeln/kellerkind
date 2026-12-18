import 'package:material_ui/material_ui.dart';

import 'ble/device_manager.dart';
import 'ui/devices_screen.dart';
import 'update/update_overlay.dart';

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
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.deepOrange,
          brightness: Brightness.dark,
        ),
      ),
      builder: (context, child) => UpdateOverlay(child: child!),
      home: DevicesScreen(manager: manager),
    );
  }
}
