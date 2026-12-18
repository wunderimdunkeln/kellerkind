import 'package:material_ui/material_ui.dart';

import 'app_state.dart';
import 'theme/kellerkind_theme.dart';
import 'ui/library_screen.dart';
import 'update/update_overlay.dart';

void main() {
  runApp(KellerkindApp(app: AppState()));
}

class KellerkindApp extends StatelessWidget {
  const KellerkindApp({super.key, required this.app});

  final AppState app;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Kellerkind',
      debugShowCheckedModeBanner: false,
      theme: kellerkindTheme(),
      builder: (context, child) => UpdateOverlay(child: child!),
      home: LibraryScreen(app: app),
    );
  }
}
