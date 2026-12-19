import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'app_state.dart';
import 'recovery/ride_recovery_prompt.dart';
import 'theme/kellerkind_theme.dart';
import 'ui/coach/coach_screen.dart';
import 'update/update_overlay.dart';

Future<void> main() async {
  // Asset loading (workout library) and path_provider need the binding.
  WidgetsFlutterBinding.ensureInitialized();
  final app = AppState(dataDir: await getApplicationSupportDirectory());
  await app.loadLocal();
  runApp(KellerkindApp(app: app));
  // Trainer and strap from last time, as soon as they are switched on.
  app.devices.autoConnect();
  // Local profile and remembered login; syncing runs in the background.
  await app.account.init();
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
      builder: (context, child) => UpdateOverlay(
        controller: app.updates,
        autoCheck: app.settings.autoUpdateCheck.value,
        child: child!,
      ),
      home: RideRecoveryPrompt(
        app: app,
        child: CoachScreen(app: app, history: app.history, isHome: true),
      ),
    );
  }
}
