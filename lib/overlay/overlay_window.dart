import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:window_manager/window_manager.dart' as wm;

/// What the overlay mode needs from the app window. The real one drives the
/// native Windows window; tests and non-desktop platforms use [NoopOverlayWindow].
abstract interface class OverlayWindow {
  /// Whether this platform can do overlay mode at all.
  bool get supported;

  /// Small, frameless, always on top, at [opacity] (0..1).
  Future<void> enter(Size size, double opacity);

  Future<void> setOpacity(double opacity);

  /// Back to the normal window, at its previous size and place.
  Future<void> exit();

  /// Starts moving the window with the mouse (called on pan start).
  void startDragging();
}

class NoopOverlayWindow implements OverlayWindow {
  @override
  bool get supported => false;
  @override
  Future<void> enter(Size size, double opacity) async {}
  @override
  Future<void> setOpacity(double opacity) async {}
  @override
  Future<void> exit() async {}
  @override
  void startDragging() {}
}

/// Native window via window_manager (nativeapi).
class NativeOverlayWindow implements OverlayWindow {
  wm.Window? get _window => wm.WindowManager.instance.getCurrent();

  Rect? _savedBounds;
  wm.TitleBarStyle? _savedTitleBar;

  @override
  bool get supported => true;

  @override
  Future<void> enter(Size size, double opacity) async {
    final w = _window;
    if (w == null) return;
    _savedBounds ??= w.bounds.toRect();
    _savedTitleBar ??= w.titleBarStyle;
    if (w.isMaximized) w.unmaximize();
    if (w.isFullScreen) w.isFullScreen = false;
    w.titleBarStyle = wm.TitleBarStyle.hidden;
    w.isAlwaysOnTop = true;
    // Bottom right of where the window was, so it lands on the same screen.
    final b = _savedBounds!;
    final left = b.right - size.width - 24;
    final top = b.bottom - size.height - 24;
    w.bounds = Rect.fromLTWH(left, top, size.width, size.height).toNative();
    w.opacity = opacity.clamp(0.2, 1.0);
  }

  @override
  void startDragging() => _window?.startDragging();

  @override
  Future<void> setOpacity(double opacity) async {
    _window?.opacity = opacity.clamp(0.2, 1.0);
  }

  @override
  Future<void> exit() async {
    final w = _window;
    if (w == null) return;
    w.opacity = 1.0;
    w.isAlwaysOnTop = false;
    w.titleBarStyle = _savedTitleBar ?? wm.TitleBarStyle.normal;
    final b = _savedBounds;
    if (b != null) w.bounds = b.toNative();
    _savedBounds = null;
    _savedTitleBar = null;
  }
}

OverlayWindow defaultOverlayWindow() =>
    !kIsWeb && Platform.isWindows ? NativeOverlayWindow() : NoopOverlayWindow();

/// Overlay mode state for the ride screen: a compact always-on-top window
/// that floats over a video player.
class OverlayController extends ChangeNotifier {
  OverlayController(this.window);

  final OverlayWindow window;

  static const compactSize = Size(480, 270);

  bool active = false;

  /// Window opacity in overlay mode. The rider can tune it while riding.
  double opacity = 0.85;

  bool get supported => window.supported;

  Future<void> toggle() => active ? exit() : enter();

  Future<void> enter() async {
    if (active || !supported) return;
    active = true;
    notifyListeners();
    await window.enter(compactSize, opacity);
  }

  Future<void> exit() async {
    if (!active) return;
    active = false;
    notifyListeners();
    await window.exit();
  }

  /// Changes opacity in 5 % steps, between 30 % and 100 %.
  Future<void> adjustOpacity(int percent) async {
    opacity = ((opacity * 100).round() + percent).clamp(30, 100) / 100;
    notifyListeners();
    if (active) await window.setOpacity(opacity);
  }
}

/// Lets the rider move the frameless overlay window by dragging anywhere.
/// Unlike window_manager's DragToMoveArea it has no double-tap handler, so
/// buttons inside react at once and a double click doesn't maximise.
class OverlayDragArea extends StatelessWidget {
  const OverlayDragArea({super.key, required this.window, required this.child});

  final OverlayWindow window;
  final Widget child;

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.translucent,
    onPanStart: (_) => window.startDragging(),
    child: child,
  );
}
