import 'package:material_ui/material_ui.dart';

import '../account/account_service.dart';
import '../account/firebase_auth_client.dart';
import '../app_state.dart';
import '../theme/tokens.dart';

/// Sign in with the mybrevet account, or show who is signed in and whether
/// FTP and training history are synced.
class AccountScreen extends StatelessWidget {
  const AccountScreen({super.key, required this.app});
  final AppState app;

  @override
  Widget build(BuildContext context) {
    final account = app.account;
    return ListenableBuilder(
      listenable: account,
      builder: (context, _) => Scaffold(
        appBar: AppBar(title: const Text('Kellerkind · Konto')),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: ListView(
              padding: const EdgeInsets.all(KkSpace.xl),
              children: [
                if (account.signedIn)
                  _SignedIn(app: app)
                else
                  _SignInForm(account: account),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SignedIn extends StatelessWidget {
  const _SignedIn({required this.app});
  final AppState app;

  @override
  Widget build(BuildContext context) {
    final account = app.account;
    final (statusText, statusColor) = switch (account.state) {
      SyncState.syncing => ('Wird abgeglichen …', KkColors.inkMuted),
      SyncState.synced => ('Im Konto gespeichert', KkColors.success),
      SyncState.error => (account.error ?? 'Fehler', KkColors.danger),
      SyncState.signedOut => ('Abgemeldet', KkColors.inkMuted),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('ANGEMELDET', style: KkType.label),
        const SizedBox(height: KkSpace.s),
        Text(account.email ?? '', style: KkType.title),
        const SizedBox(height: KkSpace.l),
        Text(statusText, style: KkType.body.copyWith(color: statusColor)),
        const SizedBox(height: KkSpace.xl),
        ValueListenableBuilder(
          valueListenable: app.ftp,
          builder: (context, ftp, _) => _Row(label: 'FTP', value: '$ftp W'),
        ),
        ValueListenableBuilder(
          valueListenable: app.history,
          builder: (context, h, _) =>
              _Row(label: 'Trainings im Verlauf', value: '${h.rides.length}'),
        ),
        ValueListenableBuilder(
          valueListenable: app.weightKg,
          builder: (context, kg, _) => _Row(
            label: 'Gewicht (aus mybrevet)',
            value: kg == null ? '–' : '${kg.toStringAsFixed(1)} kg',
          ),
        ),
        const SizedBox(height: KkSpace.xl),
        Row(
          children: [
            OutlinedButton.icon(
              onPressed: account.state == SyncState.syncing
                  ? null
                  : account.sync,
              icon: const Icon(Icons.sync),
              label: const Text('Jetzt abgleichen'),
            ),
            const SizedBox(width: KkSpace.m),
            TextButton(
              onPressed: account.signOut,
              child: const Text('Abmelden'),
            ),
          ],
        ),
        const SizedBox(height: KkSpace.xl),
        Text(
          'FTP und Trainingsverlauf liegen privat in deinem mybrevet-Konto '
          'und sind auf jedem Gerät wieder da. Das Gewicht pflegst du in '
          'mybrevet unter Einstellungen → Fahrer und Leistung.',
          style: KkType.body.copyWith(color: KkColors.inkMuted),
        ),
      ],
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: KkSpace.s),
    child: Row(
      children: [
        Expanded(child: Text(label, style: KkType.body)),
        Text(value, style: KkType.body.copyWith(fontWeight: FontWeight.w600)),
      ],
    ),
  );
}

class _SignInForm extends StatefulWidget {
  const _SignInForm({required this.account});
  final AccountService account;

  @override
  State<_SignInForm> createState() => _SignInFormState();
}

class _SignInFormState extends State<_SignInForm> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  String? _message;
  bool _messageIsError = false;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action, {String? success}) async {
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await action();
      if (mounted && success != null) {
        setState(() {
          _message = success;
          _messageIsError = false;
        });
      }
    } on AuthException catch (e) {
      if (mounted) {
        setState(() {
          _message = e.message;
          _messageIsError = true;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _signIn() =>
      _run(() => widget.account.signIn(_email.text, _password.text));

  @override
  Widget build(BuildContext context) {
    return AutofillGroup(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('MYBREVET-KONTO', style: KkType.label),
          const SizedBox(height: KkSpace.s),
          const Text('Anmelden', style: KkType.title),
          const SizedBox(height: KkSpace.s),
          Text(
            'Kellerkind nutzt dasselbe Konto wie mybrevet. Dein FTP und dein '
            'Trainingsverlauf werden darin gespeichert.',
            style: KkType.body.copyWith(color: KkColors.inkMuted),
          ),
          const SizedBox(height: KkSpace.xl),
          TextField(
            controller: _email,
            enabled: !_busy,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email],
            decoration: const InputDecoration(labelText: 'E-Mail'),
          ),
          const SizedBox(height: KkSpace.l),
          TextField(
            controller: _password,
            enabled: !_busy,
            obscureText: true,
            autofillHints: const [AutofillHints.password],
            decoration: const InputDecoration(labelText: 'Passwort'),
            onSubmitted: (_) => _signIn(),
          ),
          const SizedBox(height: KkSpace.xl),
          FilledButton(
            onPressed: _busy ? null : _signIn,
            child: const Text('Anmelden'),
          ),
          const SizedBox(height: KkSpace.s),
          Row(
            children: [
              TextButton(
                onPressed: _busy
                    ? null
                    : () => _run(
                        () =>
                            widget.account.signUp(_email.text, _password.text),
                      ),
                child: const Text('Neues Konto anlegen'),
              ),
              const Spacer(),
              TextButton(
                onPressed: _busy
                    ? null
                    : () => _run(
                        () => widget.account.sendPasswordReset(_email.text),
                        success:
                            'Mail ist unterwegs. Über den Link setzt du ein '
                            'neues Passwort.',
                      ),
                child: const Text('Passwort vergessen?'),
              ),
            ],
          ),
          if (_message != null) ...[
            const SizedBox(height: KkSpace.l),
            Text(
              _message!,
              style: KkType.body.copyWith(
                color: _messageIsError ? KkColors.danger : KkColors.success,
              ),
            ),
          ],
          const SizedBox(height: KkSpace.xl),
          Text(
            'Bei mybrevet nur mit Google angemeldet? Dann gib deine '
            'Google-Adresse ein und tippe auf „Passwort vergessen?“. Mit dem '
            'Link aus der Mail legst du ein Passwort fest, danach funktioniert '
            'beides.',
            style: KkType.body.copyWith(color: KkColors.inkMuted),
          ),
        ],
      ),
    );
  }
}
