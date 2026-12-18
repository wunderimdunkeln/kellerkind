import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../ble/device_manager.dart';
import '../theme/tokens.dart';
import 'account_screen.dart';
import 'devices_screen.dart';
import 'history_screen.dart';
import 'settings_screen.dart';

/// FTP-Chip, der beim Antippen einen Dialog zum Ändern der FTP öffnet.
class FtpChip extends StatelessWidget {
  const FtpChip({super.key, required this.app});
  final AppState app;

  Future<void> _editFtp(BuildContext context) async {
    final controller = TextEditingController(text: app.ftp.value.toString());
    final result = await showDialog<int>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Deine FTP'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(suffixText: 'W'),
          onSubmitted: (v) => Navigator.pop(context, int.tryParse(v)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(context, int.tryParse(controller.text)),
            child: const Text('Speichern'),
          ),
        ],
      ),
    );
    if (result != null && result >= 50 && result <= 600) {
      app.ftp.value = result;
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: app.ftp,
      builder: (context, ftp, _) => ActionChip(
        avatar: const Icon(Icons.bolt, size: 18),
        label: Text('FTP $ftp W'),
        onPressed: () => _editFtp(context),
      ),
    );
  }
}

/// Symbole oben rechts auf der Startseite: Verlauf, Geräte, Konto,
/// Einstellungen.
List<Widget> mainNavActions(BuildContext context, AppState app) {
  void open(Widget screen) =>
      Navigator.push(context, MaterialPageRoute<void>(builder: (_) => screen));
  return [
    IconButton(
      tooltip: 'Trainingsverlauf',
      icon: const Icon(Icons.history),
      onPressed: () => open(HistoryScreen(app: app)),
    ),
    ListenableBuilder(
      listenable: app.devices,
      builder: (context, _) => IconButton(
        tooltip: 'Geräte',
        icon: Icon(
          Icons.bluetooth,
          color: app.devices.trainerState == LinkState.connected
              ? KkColors.success
              : null,
        ),
        onPressed: () => open(DevicesScreen(manager: app.devices)),
      ),
    ),
    ListenableBuilder(
      listenable: app.account,
      builder: (context, _) => IconButton(
        tooltip: app.account.signedIn
            ? 'Konto: ${app.account.email ?? ''}'
            : 'Mit mybrevet-Konto anmelden',
        icon: Icon(
          app.account.signedIn ? Icons.person : Icons.person_outline,
          color: app.account.signedIn ? KkColors.success : null,
        ),
        onPressed: () => open(AccountScreen(app: app)),
      ),
    ),
    IconButton(
      tooltip: 'Einstellungen',
      icon: const Icon(Icons.settings_outlined),
      onPressed: () => open(SettingsScreen(app: app)),
    ),
  ];
}
