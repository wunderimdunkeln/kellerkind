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

  @override
  Future<void> enter({required bool transparent}) async {
    final w = _window;
    if (w == null) return;
    _savedBounds ??= w.bounds.toRect();
    _savedTitleBar ??= w.titleBarStyle;
    _savedBackground ??= w.backgroundColor.toColor();
    _savedShadow ??= w.hasShadow;
    if (w.isMaximized) w.unmaximize();
    if (w.isFullScreen) w.isFullScreen = false;
    w.titleBarStyle = wm.TitleBarStyle.hidden;
    w.hasShadow = false;
    w.isAlwaysOnTop = true;
    w.bounds = _workAreaFor(_savedBounds!).toNative();
    await setTransparent(transparent);
  }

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

/// Overlay mode state for the ride screen: the app covers the screen,
/// always on top, and with a [transparent] background only the training
/// tiles stay visible over a video playing in another window. Clicks then
/// go through to that window everywhere except on the tiles.
class OverlayController extends ChangeNotifier {
  OverlayController(this.window, {ValueNotifier<bool>? transparent})
    : transparent = transparent ?? ValueNotifier(true);

  final OverlayWindow window;

  /// See-through background in overlay mode. Saved with the app settings.
  final ValueNotifier<bool> transparent;

  bool active = false;

  bool get supported => window.supported;

  /// Whether the app currently shows what is behind it.
  bool get seeThrough => active && transparent.value;

  List<Rect>? _tiles;
  List<Rect>? _sent;
  int _holds = 0;

  Future<void> toggle() => active ? exit() : enter();

  Future<void> enter() async {
    if (active || !supported) return;
    active = true;
    _sent = null;
    notifyListeners();
    await window.enter(transparent: transparent.value);
    await _applyRegion();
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
    if (!active) return;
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
    if (!active || !transparent.value) return;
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
