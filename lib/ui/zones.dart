import 'package:material_ui/material_ui.dart';

/// Colour for an intensity given as a fraction of FTP (Coggan zones).
Color zoneColor(double? fractionOfFtp) {
  final p = fractionOfFtp;
  if (p == null) return const Color(0xFF78909C); // free ride
  if (p < 0.56) return const Color(0xFF9E9E9E); // Z1 Regeneration
  if (p < 0.76) return const Color(0xFF42A5F5); // Z2 Grundlage
  if (p < 0.91) return const Color(0xFF66BB6A); // Z3 Tempo
  if (p < 1.06) return const Color(0xFFFFCA28); // Z4 Schwelle
  if (p < 1.21) return const Color(0xFFFF7043); // Z5 VO2max
  return const Color(0xFFE53935); // Z6+ anaerob
}

String formatDuration(num seconds) {
  final s = seconds.round();
  final h = s ~/ 3600;
  final m = (s % 3600) ~/ 60;
  final sec = s % 60;
  String two(int v) => v.toString().padLeft(2, '0');
  return h > 0 ? '$h:${two(m)}:${two(sec)}' : '${two(m)}:${two(sec)}';
}
