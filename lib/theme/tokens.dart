import 'package:material_ui/material_ui.dart';

/// Design tokens for Kellerkind. See docs/design/README.md.
///
/// The language is light, clear and angular: white surfaces, black ink,
/// hairline borders, no rounded corners, no shadows. Colour is reserved for
/// meaning (accent = "you / now", zone colours = intensity).
abstract final class KkColors {
  /// App background, a very light warm grey so white surfaces stand out.
  static const paper = Color(0xFFF5F5F2);

  /// Panels, cards, inputs.
  static const surface = Color(0xFFFFFFFF);

  /// Recessed areas: table headers, track of a progress bar.
  static const sunken = Color(0xFFEBEBE7);

  /// Hairline borders and dividers.
  static const line = Color(0xFFD6D6D0);

  /// Strong borders, focus outlines, primary buttons.
  static const ink = Color(0xFF15171A);
  static const inkMuted = Color(0xFF5B5F66);
  static const inkFaint = Color(0xFF8D9197);

  /// Signal orange: the current position, the target, the primary action
  /// during a ride. Use sparingly.
  static const accent = Color(0xFFFF5A1F);
  static const onAccent = Color(0xFFFFFFFF);

  /// Lines of the measured values on top of the workout profile.
  static const powerTrace = ink;
  static const heartRateTrace = Color(0xFFD81B60);

  /// The part of the workout profile that is already ridden.
  static const ridden = line;

  static const success = Color(0xFF1E9E5A);
  static const warning = Color(0xFFE0A100);
  static const danger = Color(0xFFD7262E);
}

/// Seven power zones in % of FTP (Coggan), with a full colour for bars and
/// highlights and a light tint for large areas such as the workout profile.
enum PowerZone {
  z1('Z1', 'Erholung', 0.00, Color(0xFF9AA0A8), Color(0xFFE3E5E8)),
  z2('Z2', 'Grundlage', 0.56, Color(0xFF2F7BE5), Color(0xFFD5E4FA)),
  z3('Z3', 'Tempo', 0.76, Color(0xFF1FA463), Color(0xFFD2EFDF)),
  z4('Z4', 'Schwelle', 0.91, Color(0xFFE8B100), Color(0xFFFAEDC2)),
  z5('Z5', 'VO2max', 1.06, Color(0xFFF26B1D), Color(0xFFFCDCC8)),
  z6('Z6', 'Anaerob', 1.21, Color(0xFFDE2F3A), Color(0xFFF7CFD2)),
  z7('Z7', 'Neuromuskulär', 1.51, Color(0xFF7A3FE0), Color(0xFFE2D5F8));

  const PowerZone(this.short, this.label, this.from, this.color, this.tint);

  final String short;
  final String label;

  /// Lower bound as fraction of FTP.
  final double from;
  final Color color;
  final Color tint;

  static PowerZone of(double fractionOfFtp) {
    for (final z in values.reversed) {
      if (fractionOfFtp >= z.from) return z;
    }
    return z1;
  }
}

/// 4 px grid.
abstract final class KkSpace {
  static const double xs = 4;
  static const double s = 8;
  static const double m = 12;
  static const double l = 16;
  static const double xl = 24;
  static const double xxl = 32;
}

abstract final class KkLine {
  static const double hair = 1;
  static const double strong = 2;

  /// Coloured marker bar on the edge of a panel (cue, zone).
  static const double marker = 4;
}

/// Type scale. Inter, tabular figures for every number so values don't jump.
abstract final class KkType {
  static const family = 'Inter';
  static const _tab = [FontFeature.tabularFigures()];

  /// Main number during a ride (power).
  static const metricXL = TextStyle(
    fontFamily: family,
    fontSize: 56,
    height: 1.0,
    fontWeight: FontWeight.w600,
    letterSpacing: -1.5,
    fontFeatures: _tab,
    color: KkColors.ink,
  );

  /// Secondary numbers (HR, cadence, interval time).
  static const metricL = TextStyle(
    fontFamily: family,
    fontSize: 36,
    height: 1.0,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.8,
    fontFeatures: _tab,
    color: KkColors.ink,
  );

  static const metricM = TextStyle(
    fontFamily: family,
    fontSize: 22,
    height: 1.1,
    fontWeight: FontWeight.w600,
    fontFeatures: _tab,
    color: KkColors.ink,
  );

  /// Unit after a number (W, bpm, rpm).
  static const unit = TextStyle(
    fontFamily: family,
    fontSize: 14,
    fontWeight: FontWeight.w500,
    color: KkColors.inkMuted,
  );

  /// Small caps label above a value.
  static const label = TextStyle(
    fontFamily: family,
    fontSize: 11,
    height: 1.2,
    fontWeight: FontWeight.w600,
    letterSpacing: 1.0,
    color: KkColors.inkMuted,
  );

  /// Coach text during a ride.
  static const cue = TextStyle(
    fontFamily: family,
    fontSize: 19,
    height: 1.35,
    fontWeight: FontWeight.w500,
    color: KkColors.ink,
  );

  static const title = TextStyle(
    fontFamily: family,
    fontSize: 20,
    height: 1.2,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.2,
    color: KkColors.ink,
  );

  static const body = TextStyle(
    fontFamily: family,
    fontSize: 14,
    height: 1.45,
    fontWeight: FontWeight.w400,
    color: KkColors.ink,
  );
}

/// Formats a duration as m:ss or h:mm:ss.
String formatClock(Duration d) {
  final neg = d.isNegative;
  final s = d.inSeconds.abs();
  final h = s ~/ 3600;
  final m = (s % 3600) ~/ 60;
  final sec = (s % 60).toString().padLeft(2, '0');
  final body = h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$sec' : '$m:$sec';
  return neg ? '-$body' : body;
}
