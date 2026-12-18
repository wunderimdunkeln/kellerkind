import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nativeapi/nativeapi.dart' as native;
import 'package:window_manager/window_manager.dart' as wm;

import 'click_region.dart';

/// What the overlay mode needs from the app window. The real one drives the
/// native Windows window; tests and non-desktop platforms use [NoopOverlayWindow].
abstract interface class OverlayWindow {
  /// Whether this platform can do overlay mode at all.
  bool get supported;

  /// Frameless and always on top, covering the work area of the screen the
  /// window is on. With [transparent] the background is see-through.
  Future<void> enter({required bool transparent});

  /// Switches the see-through background on or off while in overlay mode.
  /// Off also makes the whole window take clicks again.
  Future<void> setTransparent(bool transparent);

  /// Clicks only land in [rects] (logical pixels in the window); everywhere
  /// else they go to the window behind. Null: the whole window takes clicks.
  Future<void> setClickRegion(List<Rect>? rects);

  /// The small variant: a frameless, always-on-top window of [size] at the
  /// bottom right of the screen, at [opacity] (0..1).
  Future<void> enterCompact(Size size, double opacity);

  /// Window opacity of the small variant.
  Future<void> setOpacity(double opacity);

  /// Starts moving the window with the mouse (small variant, on pan start).
  void startDragging();

  /// Back to the normal window, at its previous size and place.
  Future<void> exit();
}

class NoopOverlayWindow implements OverlayWindow {
  @override
  bool get supported => false;
  @override
  Future<void> enter({required bool transparent}) async {}
  @override
  Future<void> setTransparent(bool transparent) async {}
  @override
  Future<void> setClickRegion(List<Rect>? rects) async {}
  @override
  Future<void> enterCompact(Size size, double opacity) async {}
  @override
  Future<void> setOpacity(double opacity) async {}
  @override
  void startDragging() {}
  @override
  Future<void> exit() async {}
}

/// Native window via window_manager / nativeapi.
///
/// See-through: a background colour with alpha below 255 lets the
/// compositor show the desktop wherever Flutter paints nothing.
/// Click-through: the window shape (a window region on Windows) is set to
/// the tiles, so the system sends clicks outside them to the window behind.
class NativeOverlayWindow implements OverlayWindow {
  wm.Window? get _window => wm.WindowManager.instance.getCurrent();

  Rect? _savedBounds;
  wm.TitleBarStyle? _savedTitleBar;
  Color? _savedBackground;
  bool? _savedShadow;
  bool _transparent = false;

  @override
  bool get supported => true;

  /// Remembers the normal window once and makes it frameless and always on
  /// top. Switching between the two overlay variants keeps the first save.
  wm.Window? _prepare() {
    final w = _window;
    if (w == null) return null;
    _savedBounds ??= w.bounds.toRect();
    _savedTitleBar ??= w.titleBarStyle;
    _savedBackground ??= w.backgroundColor.toColor();
    _savedShadow ??= w.hasShadow;
    if (w.isMaximized) w.unmaximize();
    if (w.isFullScreen) w.isFullScreen = false;
    w.titleBarStyle = wm.TitleBarStyle.hidden;
    w.isAlwaysOnTop = true;
    return w;
  }

  @override
  Future<void> enter({required bool transparent}) async {
    final w = _prepare();
    if (w == null) return;
    w.opacity = 1.0;
    w.hasShadow = false;
    w.bounds = _workAreaFor(_savedBounds!).toNative();
    await setTransparent(transparent);
  }

  @override
  Future<void> enterCompact(Size size, double opacity) async {
    final w = _prepare();
    if (w == null) return;
    await setTransparent(false);
    w.hasShadow = _savedShadow ?? true;
    // Bottom right of the screen the window is on.
    final area = _workAreaFor(_savedBounds!);
    w.bounds = Rect.fromLTWH(
      area.right - size.width - 24,
      area.bottom - size.height - 24,
      size.width,
      size.height,
    ).toNative();
    w.opacity = opacity.clamp(0.2, 1.0);
  }

  @override
  Future<void> setOpacity(double opacity) async {
    _window?.opacity = opacity.clamp(0.2, 1.0);
  }

  @override
  void startDragging() => _window?.startDragging();

  /// The work area (screen minus taskbar) of the display under the middle
  /// of [bounds], or the primary one.
  Rect _workAreaFor(Rect bounds) {
    final dm = native.DisplayManager.instance;
    for (final d in dm.getAll()) {
      final area = d.workArea;
      final r = Rect.fromLTWH(area.x, area.y, area.width, area.height);
      if (r.contains(bounds.center)) return r;
    }
    final p = dm.getPrimary()?.workArea;
    return p == null ? bounds : Rect.fromLTWH(p.x, p.y, p.width, p.height);
  }

  @override
  Future<void> setTransparent(bool transparent) async {
    final w = _window;
    if (w == null) return;
    _transparent = transparent;
    if (transparent) {
      w.backgroundColor = const Color(0x00000000).toNative();
    } else {
      w.setShape(null);
      w.backgroundColor = (_savedBackground ?? const Color(0xFFFFFFFF))
          .withAlpha(255)
          .toNative();
    }
  }

  @override
  Future<void> setClickRegion(List<Rect>? rects) async {
    final w = _window;
    if (w == null) return;
    if (!_transparent || rects == null || rects.isEmpty) {
      w.setShape(null);
      return;
    }
    final shape = native.WindowShape.create();
    if (shape == null) return;
    for (final p in regionPolygon(rects)) {
      shape.addPoint(native.Point(x: p.dx, y: p.dy));
    }
    w.setShape(shape);
    shape.dispose();
  }

  @override
  Future<void> exit() async {
    final w = _window;
    if (w == null) return;
    w.setShape(null);
    w.opacity = 1.0;
    final bg = _savedBackground;
    if (bg != null) w.backgroundColor = bg.toNative();
    _transparent = false;
    w.isAlwaysOnTop = false;
    w.hasShadow = _savedShadow ?? true;
    w.titleBarStyle = _savedTitleBar ?? wm.TitleBarStyle.normal;
    final b = _savedBounds;
    if (b != null) w.bounds = b.toNative();
    _savedBounds = null;
    _savedTitleBar = null;
    _savedBackground = null;
    _savedShadow = null;
  }
}

OverlayWindow defaultOverlayWindow() =>
    !kIsWeb && Platform.isWindows ? NativeOverlayWindow() : NoopOverlayWindow();

/// The two overlay variants.
enum OverlayMode {
  /// The app covers the screen; with a transparent background only the
  /// tiles stay visible.
  screen,

  /// One small window with everything in a single block, at an adjustable
  /// opacity, that the rider moves wherever it fits.
  compact,
}

/// Overlay mode state for the ride screen. [OverlayMode.screen]: the app
/// covers the screen,
/// always on top, and with a [transparent] background only the training
/// tiles stay visible over a video playing in another window. Clicks then
/// go through to that window everywhere except on the tiles.
class OverlayController extends ChangeNotifier {
  OverlayController(this.window, {ValueNotifier<bool>? transparent})
    : transparent = transparent ?? ValueNotifier(true);

  final OverlayWindow window;

  /// See-through background in overlay mode. Saved with the app settings.
  final ValueNotifier<bool> transparent;

  static const compactSize = Size(480, 270);

  bool active = false;

  /// Which variant is on while [active].
  OverlayMode mode = OverlayMode.screen;

  bool get compact => active && mode == OverlayMode.compact;

  /// Window opacity of the small variant, 30–100 %.
  double opacity = 0.85;

  bool get supported => window.supported;

  /// Whether the app currently shows what is behind it.
  bool get seeThrough =>
      active && mode == OverlayMode.screen && transparent.value;

  List<Rect>? _tiles;
  List<Rect>? _sent;
  int _holds = 0;

  /// Key O: full-screen overlay on or off (from the small window: over to
  /// the full-screen one).
  Future<void> toggle() =>
      active && mode == OverlayMode.screen ? exit() : enter();

  /// Full-screen variant. Also switches over from the small one.
  Future<void> enter() async {
    if (!supported || (active && mode == OverlayMode.screen)) return;
    active = true;
    mode = OverlayMode.screen;
    _sent = null;
    notifyListeners();
    await window.enter(transparent: transparent.value);
    await _applyRegion();
  }

  /// Small-window variant. Also switches over from the full-screen one.
  Future<void> enterCompact() async {
    if (!supported || compact) return;
    active = true;
    mode = OverlayMode.compact;
    _sent = null;
    notifyListeners();
    await window.enterCompact(compactSize, opacity);
  }

  /// Changes the small window's opacity in 5 % steps, 30–100 %.
  Future<void> adjustOpacity(int percent) async {
    opacity = ((opacity * 100).round() + percent).clamp(30, 100) / 100;
    notifyListeners();
    if (compact) await window.setOpacity(opacity);
  }

  Future<void> exit() async {
    if (!active) return;
    active = false;
    _sent = null;
    notifyListeners();
    await window.exit();
  }

  Future<void> setTransparent(bool value) async {
    if (transparent.value == value) return;
    transparent.value = value;
    notifyListeners();
    if (!active || mode != OverlayMode.screen) return;
    _sent = null;
    await window.setTransparent(value);
    await _applyRegion();
  }

  /// Where the tiles are now; the HUD reports this after each layout.
  Future<void> updateTiles(List<Rect> rects) async {
    _tiles = rects;
    await _applyRegion();
  }

  /// Runs [action] (e.g. a dialog) with the whole window taking clicks,
  /// so a dialog in the middle of the screen can be used.
  Future<T> whileCapturingAll<T>(Future<T> Function() action) async {
    _holds++;
    await _applyRegion();
    try {
      return await action();
    } finally {
      _holds--;
      await _applyRegion();
    }
  }

  Future<void> _applyRegion() async {
    if (!seeThrough) return;
    final region = _holds > 0 ? null : _tiles;
    if (_sameRects(region, _sent) && _sent != null) return;
    _sent = region;
    await window.setClickRegion(region);
  }

  static bool _sameRects(List<Rect>? a, List<Rect>? b) {
    if (a == null || b == null) return a == b;
    return listEquals(a, b);
  }
}

/// Lets the rider move the small overlay window by dragging anywhere.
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
