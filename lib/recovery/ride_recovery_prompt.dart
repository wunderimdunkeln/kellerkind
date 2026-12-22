import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../ui/ride_screen.dart';
import '../ui/routes/route_ride_screen.dart';
import '../theme/tokens.dart';

/// Rides shorter than this are dropped without asking.
const minRecoverableSec = 60;

/// Wraps the start screen. If the last ride was interrupted (crash, window
/// closed, update), it offers to continue or save it.
class RideRecoveryPrompt extends StatefulWidget {
  const RideRecoveryPrompt({super.key, required this.app, required this.child});

  final AppState app;
  final Widget child;

  @override
  State<RideRecoveryPrompt> createState() => _RideRecoveryPromptState();
}

enum _Choice { resume, save, discard }

class _RideRecoveryPromptState extends State<RideRecoveryPrompt> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  Future<void> _check() async {
    final store = widget.app.rides;
    if (store == null) return;
    final c = await store.loadCheckpoint();
    if (c != null) {
      await _offer(
        name: c.workout.name,
        savedAt: c.savedAt,
        riddenSec: c.riddenSec,
        clear: store.clearCheckpoint,
        screen: (saveOnly) => RideScreen(
          app: widget.app,
          workout: c.workout,
          ftp: c.ftp,
          route: c.route,
          resume: c,
          saveOnly: saveOnly,
        ),
      );
    }
    final r = await store.loadRouteCheckpoint();
    if (r != null) {
      await _offer(
        name: r.route.name,
        savedAt: r.savedAt,
        riddenSec: r.samples.length,
        clear: store.clearRouteCheckpoint,
        screen: (saveOnly) => RouteRideScreen(
          app: widget.app,
          route: r.route,
          resume: r,
          saveOnly: saveOnly,
        ),
      );
    }
  }

  Future<void> _offer({
    required String name,
    required DateTime savedAt,
    required int riddenSec,
    required Future<void> Function() clear,
    required Widget Function(bool saveOnly) screen,
  }) async {
    if (!mounted) return;
    if (riddenSec < minRecoverableSec) return clear();
    final choice = await _ask(name, savedAt, riddenSec);
    if (!mounted) return;
    switch (choice) {
      case _Choice.resume || _Choice.save:
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => screen(choice == _Choice.save),
          ),
        );
      case _Choice.discard:
        await clear();
      case null:
        break;
    }
  }

  Future<_Choice?> _ask(String name, DateTime t, int riddenSec) async {
    String two(int x) => x.toString().padLeft(2, '0');
    final when =
        '${two(t.day)}.${two(t.month)}. um ${two(t.hour)}:${two(t.minute)} Uhr';
    final ridden = formatClock(Duration(seconds: riddenSec));
    while (true) {
      if (!mounted) return null;
      final choice = await showDialog<_Choice>(
        context: context,
        barrierDismissible: false,
        builder: (context) => AlertDialog(
          title: const Text('Unterbrochene Fahrt gefunden'),
          content: Text(
            '„$name“ wurde am $when nach $ridden Fahrzeit '
            'unterbrochen. Du kannst an dieser Stelle weiterfahren oder die '
            'Fahrt so speichern, wie sie ist.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, _Choice.discard),
              child: const Text('Verwerfen'),
            ),
            OutlinedButton(
              onPressed: () => Navigator.pop(context, _Choice.save),
              child: const Text('Speichern und beenden'),
            ),
            FilledButton(
              autofocus: true,
              onPressed: () => Navigator.pop(context, _Choice.resume),
              child: const Text('Weiterfahren'),
            ),
          ],
        ),
      );
      if (choice != _Choice.discard || !mounted) return choice;
      final sure = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Fahrt verwerfen?'),
          content: const Text(
            'Die Fahrt landet nicht im Trainingsverlauf und kann nicht mehr '
            'exportiert werden.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Zurück'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Verwerfen'),
            ),
          ],
        ),
      );
      if (sure == true) return _Choice.discard;
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
