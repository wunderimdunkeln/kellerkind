/// Auswertung der FTP-Tests: aus den aufgezeichneten Leistungswerten eines
/// Test-Workouts eine neue FTP berechnen, und beim Rampentest den Abbruch
/// erkennen. Reines Dart, damit es ohne Flutter testbar ist.
library;

import 'dart:math' as math;

import '../workouts/workout.dart';

/// Wie ein Test-Workout ausgewertet wird.
enum FtpTestMethod {
  /// 75 % der besten 1-Minuten-Leistung.
  ramp,

  /// 95 % des Schnitts über den 20-Minuten-Block.
  twenty,

  /// 90 % des besseren von zwei 8-Minuten-Blöcken.
  twoByEight,

  /// Critical Power aus zwei Bestleistungen (z. B. 3 und 12 Minuten).
  criticalPower,

  /// Schnitt über einen langen, frei gefahrenen Block (mindestens 35 min).
  longBlock,
}

/// Welche Workouts FTP-Tests sind und wie sie ausgewertet werden.
const ftpTestMethods = {
  'kk-rampentest': FtpTestMethod.ramp,
  'kk-ftp-test-20': FtpTestMethod.twenty,
  'kk-leistungsprofil': FtpTestMethod.twenty,
  'kk-ftp-test-2x8': FtpTestMethod.twoByEight,
  'kk-cp-test': FtpTestMethod.criticalPower,
  'vk-critical-power-cp-test': FtpTestMethod.criticalPower,
  'kk-ftp-test-lang': FtpTestMethod.longBlock,
};

FtpTestMethod? ftpTestMethodOf(Workout w) => ftpTestMethods[w.id];

/// Ergebnis einer Auswertung: entweder eine FTP oder ein Grund, warum es
/// keine gibt.
class FtpTestResult {
  const FtpTestResult({
    required this.method,
    this.ftp,
    required this.explanation,
  });

  final FtpTestMethod method;

  /// Neue FTP in Watt, null wenn der Test nicht auswertbar war.
  final int? ftp;

  /// Kurzer deutscher Satz, wie der Wert zustande kam (oder warum nicht).
  final String explanation;

  bool get hasFtp => ftp != null;
}

/// Plausibler Bereich, den auch das Profil akzeptiert.
const _minFtp = 50;
const _maxFtp = 600;

/// Anteil der Sekunden eines festen Blocks, die mit Leistung aufgezeichnet
/// sein müssen. Darunter wurde gekürzt oder der Trainer war weg.
const _minCoverage = 0.95;

/// Minimale Dauer des langen Testblocks.
const longBlockMinSec = 35 * 60;

/// Wertet einen gefahrenen Test aus. [samples] sind die aufgezeichneten
/// Sekunden: `t` ist die Workout-Sekunde, `power` die Leistung (null ohne
/// Messwert). Gibt null zurück, wenn [workout] kein auswertbarer Test ist.
FtpTestResult? evaluateFtpTest(
  Workout workout,
  Iterable<({int t, int? power})> samples,
) {
  final method = ftpTestMethodOf(workout);
  if (method == null) return null;
  final power = <int, int>{
    for (final s in samples)
      if (s.power != null) s.t: s.power!,
  };
  final blocks = _blocks(workout);
  final free = [
    for (final b in blocks)
      if (b.segment.isFree && b.segment.durationSec >= 60) b,
  ];

  FtpTestResult fail(String why) =>
      FtpTestResult(method: method, explanation: why);
  FtpTestResult ok(double ftp, String how) {
    final w = ftp.round();
    if (w < _minFtp || w > _maxFtp) {
      return fail('Das Ergebnis ($w W) ist nicht plausibel.');
    }
    return FtpTestResult(method: method, ftp: w, explanation: how);
  }

  switch (method) {
    case FtpTestMethod.ramp:
      final work = blocks.where((b) => b.segment.kind == SegmentKind.work);
      if (work.isEmpty) return fail('Der Test hat keine Stufen.');
      final from = work.first.start;
      final to = work.last.end;
      final best = _bestWindow(power, from, to, 60);
      if (best == null) {
        return fail(
          'Für eine Auswertung fehlt mindestens eine volle Minute '
          'mit Leistungswerten in der Rampe.',
        );
      }
      return ok(
        best * 0.75,
        '75 % deiner besten Minute in der Rampe (${best.round()} W).',
      );

    case FtpTestMethod.twenty:
      final block = free.where((b) => b.segment.durationSec == 1200);
      if (block.isEmpty) return fail('Der Test hat keinen 20-Minuten-Block.');
      final avg = _average(power, block.first, _minCoverage);
      if (avg == null) {
        return fail(
          'Der 20-Minuten-Block wurde nicht vollständig gefahren '
          'oder es fehlen Leistungswerte.',
        );
      }
      return ok(
        avg * 0.95,
        '95 % deines 20-Minuten-Schnitts (${avg.round()} W).',
      );

    case FtpTestMethod.twoByEight:
      final avgs = [
        for (final b in free.where((b) => b.segment.durationSec == 480))
          _average(power, b, _minCoverage),
      ].whereType<double>().toList();
      if (avgs.isEmpty) {
        return fail(
          'Keiner der beiden 8-Minuten-Blöcke wurde vollständig '
          'gefahren.',
        );
      }
      final best = avgs.reduce(math.max);
      return ok(
        best * 0.9,
        '90 % deines besseren 8-Minuten-Schnitts (${best.round()} W).',
      );

    case FtpTestMethod.criticalPower:
      // Die beiden längsten freien Blöcke; ein kurzer Sprint davor zählt nicht.
      final efforts = [...free]
        ..sort((a, b) => b.segment.durationSec - a.segment.durationSec);
      if (efforts.length < 2) return fail('Der Test hat keine zwei Blöcke.');
      final long = efforts[0], short = efforts[1];
      final pLong = _average(power, long, _minCoverage);
      final pShort = _average(power, short, _minCoverage);
      if (pLong == null || pShort == null) {
        return fail('Beide Testblöcke müssen vollständig gefahren sein.');
      }
      final tLong = long.segment.durationSec,
          tShort = short.segment.durationSec;
      // Arbeit = CP · t + W′ → CP ist die Steigung zwischen beiden Punkten.
      final cp = (pLong * tLong - pShort * tShort) / (tLong - tShort);
      final wPrime = (pShort - cp) * tShort;
      if (cp <= 0 || wPrime <= 0) {
        return fail(
          'Der kürzere Block war nicht stärker als der längere, '
          'daraus lässt sich keine Critical Power berechnen.',
        );
      }
      return ok(
        cp,
        'Critical Power aus ${tShort ~/ 60} min (${pShort.round()} W) und '
        '${tLong ~/ 60} min (${pLong.round()} W), '
        'W′ ${(wPrime / 1000).toStringAsFixed(1)} kJ.',
      );

    case FtpTestMethod.longBlock:
      if (free.isEmpty) return fail('Der Test hat keinen freien Block.');
      final block = free.reduce(
        (a, b) => a.segment.durationSec >= b.segment.durationSec ? a : b,
      );
      // Der Block darf vorzeitig beendet werden; es zählt, was gefahren ist.
      final values = [
        for (var t = block.start; t < block.end; t++)
          if (power[t] != null) power[t]!,
      ];
      if (values.length < longBlockMinSec) {
        return fail(
          'Für den langen Test braucht es mindestens '
          '${longBlockMinSec ~/ 60} Minuten im Testblock.',
        );
      }
      final avg = values.reduce((a, b) => a + b) / values.length;
      return ok(
        avg,
        'Dein Schnitt über ${values.length ~/ 60} Minuten im Testblock.',
      );
  }
}

class _Block {
  const _Block(this.segment, this.start);
  final WorkoutSegment segment;
  final int start;
  int get end => start + segment.durationSec;
}

List<_Block> _blocks(Workout w) {
  final blocks = <_Block>[];
  var start = 0;
  for (final s in w.segments) {
    blocks.add(_Block(s, start));
    start += s.durationSec;
  }
  return blocks;
}

/// Schnitt über [b], wenn mindestens [coverage] der Sekunden einen Wert haben.
double? _average(Map<int, int> power, _Block b, double coverage) {
  var sum = 0, n = 0;
  for (var t = b.start; t < b.end; t++) {
    final p = power[t];
    if (p == null) continue;
    sum += p;
    n++;
  }
  if (n == 0 || n < b.segment.durationSec * coverage) return null;
  return sum / n;
}

/// Bester Schnitt über [len] lückenlose Sekunden zwischen [from] und [to].
double? _bestWindow(Map<int, int> power, int from, int to, int len) {
  double? best;
  var sum = 0, run = 0;
  for (var t = from; t < to; t++) {
    final p = power[t];
    if (p == null) {
      sum = 0;
      run = 0;
      continue;
    }
    sum += p;
    run++;
    if (run > len) {
      sum -= power[t - len]!;
      run = len;
    }
    if (run == len && (best == null || sum / len > best)) best = sum / len;
  }
  return best;
}

/// Erkennt beim Rampentest, dass nichts mehr geht: Stillstand oder länger
/// als [lowHold] unter der Hälfte des Ziels. Dann springt die Fahrt direkt
/// ins Ausfahren.
class RampAbortDetector {
  /// Zeit unter [lowFraction] des Ziels, ab der der Test als beendet gilt.
  static const Duration lowHold = Duration(seconds: 15);
  static const double lowFraction = 0.5;

  Duration _low = Duration.zero;

  /// Mit jedem Takt aufrufen, solange eine Rampenstufe läuft. Gibt true
  /// zurück, sobald abgebrochen werden soll. Ohne Leistungswert (Trainer
  /// weg) zählt die Zeit nicht weiter, damit ein Funkloch den Test nicht
  /// beendet.
  bool update(
    Duration dt, {
    required int? target,
    required int? power,
    required bool stopped,
  }) {
    if (stopped) return true;
    if (target == null || power == null) return false;
    if (power < target * lowFraction) {
      _low += dt;
      return _low > lowHold;
    }
    _low = Duration.zero;
    return false;
  }

  void reset() => _low = Duration.zero;
}
