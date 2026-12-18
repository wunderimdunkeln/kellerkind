import 'package:material_ui/material_ui.dart';

import 'app_state.dart';
import 'ui/library_screen.dart';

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
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.deepOrange,
          brightness: Brightness.dark,
        ),
      ),
      home: LibraryScreen(app: app),
    );
  }
}
