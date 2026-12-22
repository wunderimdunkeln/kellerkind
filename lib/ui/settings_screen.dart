import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../account/account_service.dart';
import '../account/firebase_auth_client.dart';
import '../app_state.dart';
import '../ble/device_manager.dart';
import '../export/speed_profile.dart';
import '../export/strava/strava_client.dart';
import '../theme/tokens.dart';
import '../update/release_notes_view.dart';
import '../update/update_controller.dart';
import 'account_screen.dart';
import 'devices_screen.dart';
import 'history_screen.dart';

/// All settings in one place: account and login, training values, Strava,
/// Bluetooth devices, updates and app info.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.app});
  final AppState app;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Einstellungen')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            padding: const EdgeInsets.all(KkSpace.xl),
            children: [
              _AccountSection(app: app),
              _TrainingSection(app: app),
              _StravaSection(app: app),
              _DevicesSection(app: app),
              _UpdateSection(app: app),
              _AboutSection(app: app),
            ],
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ Layout

/// A white panel with a small caps label above it.
class _Section extends StatelessWidget {
  const _Section({required this.label, required this.children});
  final String label;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: KkSpace.xl),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(label.toUpperCase(), style: KkType.label),
        const SizedBox(height: KkSpace.s),
        DecoratedBox(
          decoration: BoxDecoration(
            color: KkColors.surface,
            border: Border.all(color: KkColors.line),
          ),
          child: Padding(
            padding: const EdgeInsets.all(KkSpace.l),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children,
            ),
          ),
        ),
      ],
    ),
  );
}

/// Label left, value (or a control) right.
class _Row extends StatelessWidget {
  const _Row({required this.label, this.value, this.trailing, this.color});
  final String label;
  final String? value;
  final Widget? trailing;
  final Color? color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: KkSpace.xs),
    child: Row(
      children: [
        Expanded(child: Text(label, style: KkType.body)),
        if (value != null)
          Expanded(
            child: Text(
              value!,
              textAlign: TextAlign.right,
              style: KkType.body.copyWith(
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ),
        ?trailing,
      ],
    ),
  );
}

class _Hint extends StatelessWidget {
  const _Hint(this.text, {this.color = KkColors.inkMuted});
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: KkSpace.s),
    child: Text(text, style: KkType.body.copyWith(color: color)),
  );
}

class _Buttons extends StatelessWidget {
  const _Buttons(this.children);
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: KkSpace.m),
    child: Wrap(spacing: KkSpace.s, runSpacing: KkSpace.s, children: children),
  );
}

void _toast(BuildContext context, String text) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

// ----------------------------------------------------------------- Account

class _AccountSection extends StatelessWidget {
  const _AccountSection({required this.app});
  final AppState app;

  void _openAccount(BuildContext context) => Navigator.push(
    context,
    MaterialPageRoute<void>(builder: (_) => AccountScreen(app: app)),
  );

  Future<void> _switchAccount(BuildContext context) async {
    await app.account.signOut();
    if (context.mounted) _openAccount(context);
  }

  @override
  Widget build(BuildContext context) {
    final account = app.account;
    return ListenableBuilder(
      listenable: account,
      builder: (context, _) {
        if (!account.signedIn) {
          return _Section(
            label: 'Konto & Anmeldung',
            children: [
              const _Row(label: 'Status', value: 'Nicht angemeldet'),
              const _Hint(
                'Mit deinem mybrevet-Konto werden FTP und Trainingsverlauf '
                'gesichert und sind auf jedem Gerät wieder da.',
              ),
              _Buttons([
                FilledButton(
                  onPressed: () => _openAccount(context),
                  child: const Text('Anmelden oder Konto anlegen'),
                ),
              ]),
            ],
          );
        }
        final (status, color) = switch (account.state) {
          SyncState.syncing => ('Wird abgeglichen …', KkColors.inkMuted),
          SyncState.synced => ('Im Konto gespeichert', KkColors.success),
          SyncState.error => (account.error ?? 'Fehler', KkColors.danger),
          SyncState.signedOut => ('Abgemeldet', KkColors.inkMuted),
        };
        return _Section(
          label: 'Konto & Anmeldung',
          children: [
            _Row(label: 'Angemeldet als', value: account.email ?? ''),
            _Row(label: 'Abgleich', value: status, color: color),
            _Buttons([
              OutlinedButton.icon(
                onPressed: account.state == SyncState.syncing
                    ? null
                    : account.sync,
                icon: const Icon(Icons.sync),
                label: const Text('Jetzt abgleichen'),
              ),
              OutlinedButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => _ChangePasswordDialog(account: account),
                ),
                child: const Text('Passwort ändern'),
              ),
              OutlinedButton(
                onPressed: () => _switchAccount(context),
                child: const Text('Anderes Konto verwenden'),
              ),
              TextButton(
                onPressed: account.signOut,
                child: const Text('Abmelden'),
              ),
            ]),
            const _Hint(
              'Das Konto ist dasselbe wie in mybrevet. Ein neues Passwort gilt '
              'auch dort.',
            ),
          ],
        );
      },
    );
  }
}

class _ChangePasswordDialog extends StatefulWidget {
  const _ChangePasswordDialog({required this.account});
  final AccountService account;

  @override
  State<_ChangePasswordDialog> createState() => _ChangePasswordDialogState();
}

class _ChangePasswordDialogState extends State<_ChangePasswordDialog> {
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _repeat = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _repeat.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_next.text != _repeat.text) {
      setState(() => _error = 'Die neuen Passwörter stimmen nicht überein.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.account.changePassword(_current.text, _next.text);
      if (!mounted) return;
      Navigator.pop(context);
      _toast(context, 'Passwort geändert.');
    } on AuthException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reset() async {
    final mail = widget.account.email;
    if (mail == null) return;
    setState(() => _busy = true);
    try {
      await widget.account.sendPasswordReset(mail);
      if (!mounted) return;
      Navigator.pop(context);
      _toast(context, 'Mail zum Zurücksetzen ist an $mail unterwegs.');
    } on AuthException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Passwort ändern'),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _current,
              enabled: !_busy,
              obscureText: true,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Aktuelles Passwort',
              ),
            ),
            const SizedBox(height: KkSpace.m),
            TextField(
              controller: _next,
              enabled: !_busy,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Neues Passwort (mind. 6 Zeichen)',
              ),
            ),
            const SizedBox(height: KkSpace.m),
            TextField(
              controller: _repeat,
              enabled: !_busy,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Neues Passwort wiederholen',
              ),
              onSubmitted: (_) => _save(),
            ),
            if (_busy) ...[
              const SizedBox(height: KkSpace.m),
              const LinearProgressIndicator(),
            ],
            if (_error != null) _Hint(_error!, color: KkColors.danger),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : _reset,
          child: const Text('Aktuelles vergessen?'),
        ),
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('Abbrechen'),
        ),
        FilledButton(
          onPressed: _busy ? null : _save,
          child: const Text('Speichern'),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------- Training

class _TrainingSection extends StatelessWidget {
  const _TrainingSection({required this.app});
  final AppState app;

  Future<void> _editFtp(BuildContext context) async {
    final controller = TextEditingController(text: '${app.ftp.value}');
    final result = await showDialog<int>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Deine FTP'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            suffixText: 'W',
            helperText: 'Zwischen 50 und 600 Watt',
          ),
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
  Widget build(BuildContext context) => _Section(
    label: 'Training',
    children: [
      ValueListenableBuilder(
        valueListenable: app.ftp,
        builder: (context, ftp, _) => _Row(
          label: 'FTP',
          value: '$ftp W',
          trailing: Padding(
            padding: const EdgeInsets.only(left: KkSpace.s),
            child: TextButton(
              onPressed: () => _editFtp(context),
              child: const Text('Ändern'),
            ),
          ),
        ),
      ),
      ValueListenableBuilder(
        valueListenable: app.weightKg,
        builder: (context, kg, _) => _Row(
          label: 'Gewicht (aus mybrevet)',
          value: kg == null ? '–' : '${kg.toStringAsFixed(1)} kg',
        ),
      ),
      ValueListenableBuilder(
        valueListenable: app.history,
        builder: (context, h, _) => _Row(
          label: 'Trainings im Verlauf',
          value: '${h.rides.length}',
          trailing: TextButton(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(builder: (_) => HistoryScreen(app: app)),
            ),
            child: const Text('Ansehen'),
          ),
        ),
      ),
    ],
  );
}

// ------------------------------------------------------------------ Strava

String _kmh(double v) => v.toStringAsFixed(1).replaceAll('.', ',');

/// Woher Geschwindigkeit und Strecke der Aufzeichnung kommen.
String speedSourceText(SpeedProfile p) {
  if (p.isFitted) {
    final cdA = p.cdA.toStringAsFixed(2).replaceAll('.', ',');
    return 'Geschwindigkeit und Strecke einer Fahrt werden aus deiner '
        'Leistung berechnet, so schnell wie du damit auf ebener Strecke '
        'fährst. Errechnet aus ${p.ridesUsed} flachen Außenfahrten mit '
        'Leistungsmesser in Strava (Luftwiderstand CdA $cdA m²).';
  }
  return 'Geschwindigkeit und Strecke einer Fahrt werden aus deiner '
      'Leistung berechnet, so schnell wie auf ebener Strecke. Noch mit '
      'Standardwerten (Rennrad, Oberlenker): Strava hat noch keine drei '
      'flachen Außenfahrten mit Leistungsmesser geliefert. Der '
      'Tagesvorschlag lädt sie beim Strava-Abgleich.';
}

class _StravaSection extends StatelessWidget {
  const _StravaSection({required this.app});
  final AppState app;

  Future<void> _guard(
    BuildContext context,
    Future<void> Function() action,
    String done,
  ) async {
    try {
      await action();
      if (context.mounted) _toast(context, done);
    } on StravaException catch (e) {
      if (context.mounted) _toast(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strava = app.strava;
    return ListenableBuilder(
      listenable: strava,
      builder: (context, _) {
        if (!strava.isAvailable) {
          return const _Section(
            label: 'Strava',
            children: [
              _Row(label: 'Status', value: 'Nicht verfügbar'),
              _Hint(
                'Diese Version wurde ohne Strava-Zugangsdaten gebaut. Fahrten '
                'lassen sich trotzdem als FIT-Datei speichern.',
              ),
            ],
          );
        }
        return _Section(
          label: 'Strava',
          children: [
            _Row(
              label: 'Status',
              value: strava.isConnected
                  ? 'Verbunden${strava.athleteName == null ? '' : ' als ${strava.athleteName}'}'
                  : 'Nicht verbunden',
              color: strava.isConnected ? KkColors.success : null,
            ),
            if (strava.busy) ...[
              const SizedBox(height: KkSpace.s),
              const LinearProgressIndicator(),
            ],
            if (strava.lastError != null && !strava.busy)
              _Hint(strava.lastError!),
            _Hint(
              strava.isConnected
                  ? 'Nach jeder Fahrt kannst du sie mit einem Klick zu Strava '
                        'hochladen.'
                  : 'Beim Verbinden öffnet sich Strava im Browser. Dort das '
                        'Hochladen von Aktivitäten erlauben.',
            ),
            ValueListenableBuilder(
              valueListenable: app.speedProfile,
              builder: (context, p, _) => _Row(
                label: 'Geschwindigkeit',
                value: '200 W ≈ ${_kmh(p.steadyKmh(200))} km/h',
              ),
            ),
            ValueListenableBuilder(
              valueListenable: app.speedProfile,
              builder: (context, p, _) => _Hint(speedSourceText(p)),
            ),
            _Buttons([
              if (strava.isConnected)
                OutlinedButton(
                  onPressed: strava.busy
                      ? null
                      : () => _guard(
                          context,
                          strava.disconnect,
                          'Strava getrennt.',
                        ),
                  child: const Text('Trennen'),
                )
              else
                FilledButton(
                  onPressed: strava.busy
                      ? null
                      : () => _guard(
                          context,
                          strava.connect,
                          'Mit Strava verbunden.',
                        ),
                  child: const Text('Mit Strava verbinden'),
                ),
            ]),
          ],
        );
      },
    );
  }
}

// ----------------------------------------------------------------- Devices

class _DevicesSection extends StatelessWidget {
  const _DevicesSection({required this.app});
  final AppState app;

  static String _state(LinkState s) => switch (s) {
    LinkState.connected => 'Verbunden',
    LinkState.connecting => 'Verbindet …',
    LinkState.reconnecting => 'Sucht …',
    LinkState.disconnected => 'Nicht verbunden',
  };

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: app.devices,
    builder: (context, _) => _Section(
      label: 'Geräte',
      children: [
        _Row(
          label: 'Smarttrainer',
          value: _state(app.devices.trainerState),
          color: app.devices.trainerState == LinkState.connected
              ? KkColors.success
              : null,
        ),
        _Row(
          label: 'Pulsgurt',
          value: _state(app.devices.hrState),
          color: app.devices.hrState == LinkState.connected
              ? KkColors.success
              : null,
        ),
        _Buttons([
          OutlinedButton.icon(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => DevicesScreen(manager: app.devices),
              ),
            ),
            icon: const Icon(Icons.bluetooth),
            label: const Text('Geräte verbinden'),
          ),
        ]),
      ],
    ),
  );
}

// ----------------------------------------------------------------- Updates

class _UpdateSection extends StatelessWidget {
  const _UpdateSection({required this.app});
  final AppState app;

  static String _time(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:'
      '${t.minute.toString().padLeft(2, '0')} Uhr';

  @override
  Widget build(BuildContext context) {
    final u = app.updates;
    return ListenableBuilder(
      listenable: Listenable.merge([u, app.settings.autoUpdateCheck]),
      builder: (context, _) {
        final version = u.current?.toString() ?? 'Entwicklerversion';
        if (!u.enabled) {
          return _Section(
            label: 'Updates',
            children: [
              _Row(label: 'Installierte Version', value: version),
              const _Hint(
                'Updates gibt es nur für die installierte Windows-Version.',
              ),
            ],
          );
        }
        final info = u.info;
        final (status, color) = switch (u.phase) {
          UpdatePhase.idle => ('Noch nicht geprüft', null),
          UpdatePhase.checking => ('Wird geprüft …', null),
          UpdatePhase.upToDate => (
            'Aktuell${u.lastChecked == null ? '' : ' (geprüft ${_time(u.lastChecked!)})'}',
            KkColors.success,
          ),
          UpdatePhase.available => (
            'Version ${info?.version} ist verfügbar',
            KkColors.accent,
          ),
          UpdatePhase.downloading => ('Wird heruntergeladen …', null),
          UpdatePhase.failed => (u.error ?? 'Fehler', KkColors.danger),
        };
        return _Section(
          label: 'Updates',
          children: [
            _Row(label: 'Installierte Version', value: version),
            _Row(label: 'Status', value: status, color: color),
            if (u.busy) ...[
              const SizedBox(height: KkSpace.s),
              LinearProgressIndicator(
                value: u.phase == UpdatePhase.downloading ? u.progress : null,
              ),
            ],
            _Row(
              label: 'Beim Start automatisch prüfen',
              trailing: Switch(
                value: app.settings.autoUpdateCheck.value,
                onChanged: (v) => app.settings.autoUpdateCheck.value = v,
              ),
            ),
            if (info != null &&
                u.phase != UpdatePhase.upToDate &&
                info.changes.isNotEmpty) ...[
              const SizedBox(height: KkSpace.m),
              Text(
                'WAS IST NEU',
                style: KkType.label.copyWith(color: KkColors.inkMuted),
              ),
              ReleaseNotesView(changes: info.changes),
            ],
            _Buttons([
              if (info != null && u.phase != UpdatePhase.upToDate)
                FilledButton(
                  onPressed: u.busy ? null : u.install,
                  child: Text('Version ${info.version} installieren'),
                ),
              OutlinedButton.icon(
                onPressed: u.busy ? null : u.check,
                icon: const Icon(Icons.refresh),
                label: const Text('Nach Updates suchen'),
              ),
            ]),
            const _Hint(
              'Beim Installieren schließt sich Kellerkind und startet nach '
              'etwa einer Minute neu.',
            ),
          ],
        );
      },
    );
  }
}

// ------------------------------------------------------------------- About

class _AboutSection extends StatelessWidget {
  const _AboutSection({required this.app});
  final AppState app;

  @override
  Widget build(BuildContext context) {
    final dir = app.dataDir;
    return _Section(
      label: 'Über Kellerkind',
      children: [
        if (dir != null) ...[
          _Row(label: 'Datenordner', value: dir.path),
          const _Hint(
            'Hier liegen Profil, Anmeldung, Strava-Verbindung und '
            'Einstellungen dieses Computers.',
          ),
        ],
        _Buttons([
          if (dir != null)
            OutlinedButton.icon(
              onPressed: () => launchUrl(Uri.directory(dir.path)),
              icon: const Icon(Icons.folder_open),
              label: const Text('Datenordner öffnen'),
            ),
          OutlinedButton.icon(
            onPressed: () => launchUrl(
              Uri.parse(
                'https://github.com/wunderimdunkeln/kellerkind/releases',
              ),
              mode: LaunchMode.externalApplication,
            ),
            icon: const Icon(Icons.open_in_new),
            label: const Text('Alle Versionshinweise'),
          ),
        ]),
      ],
    );
  }
}
