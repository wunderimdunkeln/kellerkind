import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'release_notes_view.dart';
import 'update_controller.dart';
import 'update_service.dart';

/// Wraps the whole app (via `MaterialApp.builder`) and shows a small,
/// dismissable notice in the bottom right corner when a newer version is
/// available. Nothing is installed without a click.
class UpdateOverlay extends StatefulWidget {
  const UpdateOverlay({
    super.key,
    required this.child,
    this.controller,
    this.service,
    this.autoCheck = true,
    this.checkDelay = const Duration(seconds: 3),
  });

  final Widget child;

  /// Shared with the settings screen. Without one, the overlay makes its
  /// own from [service].
  final UpdateController? controller;

  /// Defaults to [UpdateService] for the public GitHub repo.
  final UpdateService? service;

  /// Check once, [checkDelay] after start (setting "Automatisch prüfen").
  final bool autoCheck;
  final Duration checkDelay;

  @override
  State<UpdateOverlay> createState() => _UpdateOverlayState();
}

class _UpdateOverlayState extends State<UpdateOverlay> {
  late final UpdateController _controller =
      widget.controller ?? UpdateController(service: widget.service);
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    if (widget.autoCheck && _controller.enabled) {
      // Offline or GitHub unreachable: stay quiet, try again next start.
      _timer = Timer(widget.checkDelay, () => _controller.check(quiet: true));
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    if (widget.controller == null) _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        widget.child,
        ListenableBuilder(
          listenable: _controller,
          builder: (context, _) => _controller.showNotice
              ? Positioned(
                  right: 16,
                  bottom: 16,
                  child: _UpdateCard(
                    info: _controller.info!,
                    phase: _controller.phase,
                    progress: _controller.progress,
                    error: _controller.error,
                    onInstall: _controller.install,
                    onDismiss: _controller.hideNotice,
                  ),
                )
              : const SizedBox.shrink(),
        ),
      ],
    );
  }
}

class _UpdateCard extends StatelessWidget {
  const _UpdateCard({
    required this.info,
    required this.phase,
    required this.progress,
    required this.error,
    required this.onInstall,
    required this.onDismiss,
  });

  final UpdateInfo info;
  final UpdatePhase phase;
  final double? progress;
  final String? error;
  final VoidCallback onInstall;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final busy = phase == UpdatePhase.downloading;
    return Material(
      elevation: 6,
      color: theme.colorScheme.surfaceContainerHigh,
      child: SizedBox(
        width: 360,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 8, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Version ${info.version} ist verfügbar',
                style: theme.textTheme.titleSmall,
              ),
              const SizedBox(height: 4),
              Text(switch (phase) {
                UpdatePhase.downloading =>
                  'Wird heruntergeladen. Kellerkind startet danach neu.',
                UpdatePhase.failed => error ?? 'Update fehlgeschlagen.',
                _ =>
                  'Installieren dauert etwa eine Minute. '
                      'Kellerkind startet danach neu.',
              }, style: theme.textTheme.bodySmall),
              if (info.changes.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text('Was ist neu', style: theme.textTheme.labelLarge),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 220),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.only(right: 8),
                    child: ReleaseNotesView(changes: info.changes),
                  ),
                ),
              ],
              if (busy) ...[
                const SizedBox(height: 10),
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: LinearProgressIndicator(value: progress),
                ),
              ],
              const SizedBox(height: 4),
              SizedBox(
                width: double.infinity,
                child: Wrap(
                  alignment: WrapAlignment.end,
                  children: [
                    TextButton(
                      onPressed: busy ? null : onDismiss,
                      child: const Text('Später'),
                    ),
                    TextButton(
                      onPressed: busy ? null : onInstall,
                      child: Text(
                        phase == UpdatePhase.failed
                            ? 'Erneut versuchen'
                            : 'Jetzt aktualisieren',
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
