import 'package:material_ui/material_ui.dart';

import 'app_version.dart';
import 'update_service.dart';

enum UpdatePhase {
  /// Nothing checked yet (or dev build).
  idle,
  checking,

  /// Last check found nothing newer.
  upToDate,
  available,
  downloading,

  /// Check or download failed, see [UpdateController.error].
  failed,
}

/// Update state shared by the corner notice ([UpdateOverlay]) and the
/// settings screen, so a check started in one shows up in the other.
class UpdateController extends ChangeNotifier {
  UpdateController({UpdateService? service})
    : service = service ?? UpdateService();

  final UpdateService service;

  UpdatePhase _phase = UpdatePhase.idle;
  UpdateInfo? _info;
  double? _progress;
  String? _error;
  DateTime? _lastChecked;
  bool _noticeHidden = false;

  UpdatePhase get phase => _phase;
  UpdateInfo? get info => _info;

  /// 0..1 while downloading, null if the size is unknown.
  double? get progress => _progress;

  /// German message of the last failure.
  String? get error => _error;
  DateTime? get lastChecked => _lastChecked;

  /// Release builds on Windows only.
  bool get enabled => service.enabled;
  AppVersion? get current => service.current;
  bool get busy =>
      _phase == UpdatePhase.checking || _phase == UpdatePhase.downloading;

  /// Whether the corner notice should show.
  bool get showNotice =>
      !_noticeHidden &&
      _info != null &&
      (_phase == UpdatePhase.available ||
          _phase == UpdatePhase.downloading ||
          _phase == UpdatePhase.failed);

  /// Looks for a newer release. With [quiet], a failure (offline) is not
  /// reported; that is how the check on start runs.
  Future<void> check({bool quiet = false}) async {
    if (!enabled || busy) return;
    _set(UpdatePhase.checking);
    _error = null;
    try {
      final info = await service.check();
      _lastChecked = DateTime.now();
      _info = info;
      _noticeHidden = false;
      _set(info == null ? UpdatePhase.upToDate : UpdatePhase.available);
    } on Object catch (e) {
      if (quiet) {
        _set(UpdatePhase.idle);
      } else {
        _error = 'Prüfen fehlgeschlagen: ${_describe(e)}';
        _set(UpdatePhase.failed);
      }
    }
  }

  /// Downloads and starts the installer; the app quits and restarts.
  Future<void> install() async {
    final info = _info;
    if (info == null || _phase == UpdatePhase.downloading) return;
    _progress = null;
    _error = null;
    _set(UpdatePhase.downloading);
    try {
      final file = await service.download(
        info,
        onProgress: (p) {
          _progress = p;
          notifyListeners();
        },
      );
      await service.installAndExit(file);
    } on Object catch (e) {
      _error = 'Update fehlgeschlagen: ${_describe(e)}';
      _set(UpdatePhase.failed);
    }
  }

  /// "Später" on the corner notice. The settings screen still shows it.
  void hideNotice() {
    _noticeHidden = true;
    notifyListeners();
  }

  static String _describe(Object e) {
    final s = e.toString();
    return s.startsWith('HttpException: ')
        ? s.substring('HttpException: '.length)
        : s;
  }

  void _set(UpdatePhase p) {
    _phase = p;
    notifyListeners();
  }
}
