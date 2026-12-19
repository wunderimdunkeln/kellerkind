import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:window_manager/window_manager.dart' as wm;

/// Asks before the app window closes, e.g. during a ride (Alt+F4, the
/// close button, or closing from the taskbar).
abstract class CloseGuard {
  /// While active, a close request is held and [onClose] decides: true
  /// closes the window, false keeps it open.
  void activate(Future<bool> Function() onClose);
  void deactivate();
}

CloseGuard defaultCloseGuard() =>
    !kIsWeb && Platform.isWindows ? NativeCloseGuard() : NoopCloseGuard();

/// Tests and platforms without a native window.
class NoopCloseGuard implements CloseGuard {
  Future<bool> Function()? onClose;

  @override
  void activate(Future<bool> Function() onClose) => this.onClose = onClose;

  @override
  void deactivate() => onClose = null;
}

class NativeCloseGuard implements CloseGuard {
  wm.Window? _window;
  wm.ListenerId? _listener;
  bool _asking = false;

  @override
  void activate(Future<bool> Function() onClose) {
    deactivate();
    final w = wm.WindowManager.instance.getCurrent();
    if (w == null) return;
    _window = w;
    _listener = w.addListener((e) {
      if (e is! wm.WindowCloseRequestedEvent) return;
      e.request.cancel();
      if (_asking) return;
      _asking = true;
      onClose().then((close) {
        _asking = false;
        if (!close) return;
        deactivate();
        w.close();
      });
    });
  }

  @override
  void deactivate() {
    final id = _listener;
    if (id != null) _window?.removeListener(id);
    _listener = null;
    _window = null;
  }
}
