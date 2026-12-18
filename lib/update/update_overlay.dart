import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'update_service.dart';

/// Wraps the whole app (via `MaterialApp.builder`) and shows a small,
/// dismissable notice in the bottom right corner when a newer version is
/// available. Nothing is installed without a click.
class UpdateOverlay extends StatefulWidget {
  const UpdateOverlay({
    super.key,
    required this.child,
    this.service,
    this.checkDelay = const Duration(seconds: 3),
  });

  final Widget child;

  /// Defaults to [UpdateService] for the public GitHub repo.
  final UpdateService? service;
  final Duration checkDelay;

  @override
  State<UpdateOverlay> createState() => _UpdateOverlayState();
}

enum _Phase { idle, available, downloading, failed }

class _UpdateOverlayState extends State<UpdateOverlay> {
  late final UpdateService _service = widget.service ?? UpdateService();
  Timer? _timer;
  _Phase _phase = _Phase.idle;
  UpdateInfo? _info;
  double? _progress;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (_service.enabled) {
      _timer = Timer(widget.checkDelay, _check);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _check() async {
    try {
      final info = await _service.check();
      if (!mounted || info == null) return;
      setState(() {
        _info = info;
        _phase = _Phase.available;
      });
    } catch (_) {
      // Offline or GitHub unreachable: try again on next start.
    }
  }

  Future<void> _install() async {
    final info = _info;
    if (info == null) return;
    setState(() {
      _phase = _Phase.downloading;
      _progress = null;
      _error = null;
    });
    try {
      final file = await _service.download(
        info,
        onProgress: (p) {
          if (mounted) setState(() => _progress = p);
        },
      );
      await _service.installAndExit(file);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _phase = _Phase.failed;
        _error = e.toString();
      });
    }
  }

  void _dismiss() => setState(() => _phase = _Phase.idle);

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        widget.child,
        if (_phase != _Phase.idle && _info != null)
          Positioned(
            right: 16,
            bottom: 16,
            child: _UpdateCard(
              info: _info!,
              phase: _phase,
              progress: _progress,
              error: _error,
              onInstall: _install,
              onDismiss: _dismiss,
            ),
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
  final _Phase phase;
  final double? progress;
  final String? error;
  final VoidCallback onInstall;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final busy = phase == _Phase.downloading;
    return Material(
      elevation: 6,
      color: theme.colorScheme.surfaceContainerHigh,
      child: SizedBox(
        width: 320,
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
                _Phase.downloading =>
                  'Wird heruntergeladen. Kellerkind startet danach neu.',
                _Phase.failed => 'Update fehlgeschlagen: $error',
                _ =>
                  'Installieren dauert etwa eine Minute. '
                      'Kellerkind startet danach neu.',
              }, style: theme.textTheme.bodySmall),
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
                        phase == _Phase.failed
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
