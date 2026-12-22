/// Baut individuelle Workouts für eine Kategorie, eine verfügbare Zeit und
/// eine Ziel-Schwierigkeitsstufe, inklusive deutscher Hinweise.
library;

import 'dart:math' as math;

import '../workouts/workout.dart';
import 'difficulty.dart';

const generatorSource = WorkoutSource(
  name: 'Kellerkind-Generator',
  url: '',
  license: 'Projektlizenz',
  attribution: 'Individuell erzeugt',
);

/// Ob [w] vom Generator stammt, nicht aus der Bibliothek oder dem Builder.
bool isGenerated(Workout w) => w.source.name == generatorSource.name;

/// Mögliche Intervall-Bausteine einer Kategorie.
class _Template {
  const _Template({
    required this.workSec,
    required this.power,
    required this.rest,
    this.restPower = 0.5,
    this.maxReps = 12,
    this.cadence,
  });

  final List<int> workSec;
  final List<double> power;

  /// Pausenlänge zu einer Intervalllänge.
  final int Function(int work) rest;
  final double restPower;
  final int maxReps;
  final int? cadence;
}

final Map<WorkoutCategory, _Template> _templates = {
  WorkoutCategory.tempo: _Template(
    workSec: [600, 900, 1200, 1500, 1800, 2400],
    power: [0.78, 0.82, 0.86],
    rest: (_) => 300,
    maxReps: 4,
    cadence: 85,
  ),
  WorkoutCategory.sweetspot: _Template(
    workSec: [360, 480, 600, 720, 900, 1200, 1500, 1800],
    power: [0.88, 0.91, 0.94],
    rest: (w) => w <= 600 ? 180 : 300,
    maxReps: 6,
    cadence: 90,
  ),
  WorkoutCategory.threshold: _Template(
    workSec: [300, 360, 480, 600, 720, 900, 1200],
    power: [0.95, 0.98, 1.02],
    rest: (w) => math.min(300, math.max(180, w ~/ 2)),
    maxReps: 6,
    cadence: 90,
  ),
  WorkoutCategory.overunder: _Template(
    workSec: [360, 540, 720, 900],
    power: [1.05, 1.08, 1.12],
    rest: (_) => 300,
    maxReps: 5,
    cadence: 90,
  ),
  WorkoutCategory.vo2max: _Template(
    workSec: [60, 90, 120, 180, 240, 300],
    power: [1.08, 1.13, 1.18],
    rest: (w) => w,
    maxReps: 8,
    cadence: 100,
  ),
  WorkoutCategory.anaerobic: _Template(
    workSec: [30, 45, 60, 90],
    power: [1.30, 1.40, 1.50],
    rest: (w) => math.max(120, w * 3),
    maxReps: 10,
  ),
  WorkoutCategory.sprint: _Template(
    workSec: [10, 15, 20, 30],
    power: [1.6, 1.8, 2.0],
    rest: (_) => 240,
    restPower: 0.55,
    maxReps: 12,
  ),
};

/// Motivation und Technik je Kategorie, auch für Vorschläge im Builder.
const Map<WorkoutCategory, List<String>> workoutTips = {
  WorkoutCategory.recovery: [
    'Ganz locker. Heute geht es nur um Durchblutung.',
    'Wenn du reden könntest, ohne Luft zu holen, passt das Tempo.',
  ],
  WorkoutCategory.endurance: [
    'Gleichmäßig rund treten, Schultern locker lassen.',
    'Zeit zum Trinken. Ein Schluck alle 10 bis 15 Minuten.',
    'Du solltest dich noch unterhalten können.',
    'Ausdauer wächst mit der Zeit im Sattel, nicht mit dem Druck.',
  ],
  WorkoutCategory.tempo: [
    'Zügig, aber kontrolliert. Atmung ruhig und tief.',
    'Sitzposition prüfen: Hüfte ruhig, Oberkörper entspannt.',
    'Konzentrier dich auf einen runden Tritt.',
  ],
  WorkoutCategory.sweetspot: [
    'Anstrengend, aber stabil. Das ist der Bereich, der die FTP hebt.',
    'Atmung kontrollieren, nicht hecheln.',
    'Denk an etwas Schönes und bleib im Rhythmus.',
    'Ein Schluck trinken in der nächsten Pause.',
  ],
  WorkoutCategory.threshold: [
    'Das ist deine Schwelle. Gleichmäßig bleiben, nicht überziehen.',
    'Kopf runter, Blick auf die Zahl, ein Tritt nach dem anderen.',
    'Die zweite Hälfte ist Kopfsache. Du schaffst das.',
  ],
  WorkoutCategory.overunder: [
    'In den Über-Phasen baust du Laktat auf, in den Unter-Phasen lernst du, es abzubauen.',
    'Unter-Phase heißt nicht Pause. Druck halten!',
    'Trittfrequenz in den Über-Phasen hoch halten.',
  ],
  WorkoutCategory.vo2max: [
    'Hohe Trittfrequenz hilft: 95 bis 105 Umdrehungen.',
    'Die letzten 30 Sekunden zählen am meisten. Dranbleiben!',
    'Atme tief und rhythmisch, das ist hier normal.',
  ],
  WorkoutCategory.anaerobic: [
    'Voll rein, die Beine dürfen brennen.',
    'Pausen wirklich locker fahren, damit das nächste Intervall wieder knallt.',
  ],
  WorkoutCategory.sprint: [
    'Explosiv antreten, Oberkörper stabil.',
    'Volle Erholung zwischen den Sprints, sonst wird es kein Sprint.',
    'Für Sprints ist ERG oft hinderlich. Ggf. Widerstand statt ERG nutzen.',
  ],
};

String formatDuration(int sec) {
  if (sec < 60) return '$sec Sekunden';
  final m = sec ~/ 60, s = sec % 60;
  if (s == 0) return m == 1 ? '1 Minute' : '$m Minuten';
  return '$m:${s.toString().padLeft(2, '0')} Minuten';
}

String _shortDuration(int sec) {
  if (sec < 60) return '$sec s';
  if (sec % 60 == 0) return '${sec ~/ 60}';
  return '${sec ~/ 60}:${(sec % 60).toString().padLeft(2, '0')}';
}

String _pct(double p) => '${(p * 100).round()} %';

class WorkoutGenerator {
  WorkoutGenerator(this.scale);

  final DifficultyScale scale;

  /// Erzeugt ein Workout von genau [minutes] Minuten (mindestens 15), das
  /// der Stufe [targetLevel] möglichst nahekommt.
  Workout build(WorkoutCategory category, int minutes, double targetLevel) {
    final total = math.max(15, minutes) * 60;
    if (category == WorkoutCategory.recovery ||
        category == WorkoutCategory.endurance) {
      return _steady(category, total, targetLevel);
    }
    final t = _templates[category];
    if (t == null) {
      throw ArgumentError(
        'Für ${category.label} gibt es keinen Generator. Bitte ein Workout aus der Bibliothek wählen.',
      );
    }
    final warm = total >= 45 * 60 ? 600 : 420;
    final cool = total >= 45 * 60 ? 420 : 300;
    final main = total - warm - cool;

    _Plan? best;
    var bestScore = double.infinity;
    for (final work in t.workSec) {
      final rest = t.rest(work);
      for (var pi = 0; pi < t.power.length; pi++) {
        for (var reps = 1; reps <= t.maxReps; reps++) {
          final used = reps * work + (reps - 1) * rest;
          if (used > main) break;
          final plan = _Plan(
            category,
            t,
            work,
            t.power[pi],
            rest,
            reps,
            warm,
            main - used,
            cool,
          );
          final lvl = scale.levelForStress(
            category,
            workStressOf(category, plan.segments, total),
          );
          // Mittlere Intensität, mehrere Wiederholungen und wenig Füllzeit
          // bevorzugen, damit die Zeit für den Hauptteil genutzt wird.
          final score =
              (lvl - targetLevel).abs() +
              0.05 * (pi - 1).abs() +
              (reps == 1 ? 0.3 : 0) +
              1.0 * (main - used) / main;
          if (score < bestScore) {
            bestScore = score;
            best = plan;
          }
        }
      }
    }
    if (best == null) {
      // Zu wenig Zeit für ein einziges Intervall: lockere Ausdauer.
      return _steady(WorkoutCategory.endurance, total, targetLevel);
    }
    return best.toWorkout(scale);
  }

  Workout _steady(WorkoutCategory category, int total, double targetLevel) {
    final recovery = category == WorkoutCategory.recovery;
    final warm = recovery ? 300 : math.min(600, total ~/ 6);
    final cool = recovery ? 180 : math.min(420, total ~/ 8);
    final main = total - warm - cool;
    final p = recovery
        ? 0.5
        : (0.62 + 0.01 * (targetLevel.clamp(1, 10) - 1)).clamp(0.62, 0.72);
    final segs = [
      WorkoutSegment(
        durationSec: warm,
        powerStart: 0.4,
        powerEnd: p,
        kind: SegmentKind.warmup,
      ),
      WorkoutSegment(
        durationSec: main,
        powerStart: p,
        powerEnd: p,
        kind: SegmentKind.work,
        cadence: 90,
      ),
      WorkoutSegment(
        durationSec: cool,
        powerStart: p,
        powerEnd: 0.4,
        kind: SegmentKind.cooldown,
      ),
    ];
    final tips = workoutTips[category]!;
    final cues = <WorkoutCue>[
      WorkoutCue(
        atSec: 0,
        text: 'Einrollen: ${formatDuration(warm)} langsam steigern.',
        durationSec: 12,
      ),
      WorkoutCue(
        atSec: warm,
        text: '${formatDuration(main)} bei ${_pct(p)}. ${tips.first}',
        durationSec: 15,
      ),
    ];
    // Alle 10 Minuten ein Hinweis, damit es nicht langweilig wird.
    var i = 1;
    for (var at = warm + 600; at < warm + main - 60; at += 600) {
      final left = warm + main - at;
      cues.add(
        WorkoutCue(
          atSec: at,
          text:
              '${tips[i % tips.length]} Noch ${formatDuration(left - left % 60)}.',
          durationSec: 12,
        ),
      );
      i++;
    }
    cues.add(
      WorkoutCue(
        atSec: warm + main,
        text: 'Ausfahren. Gut gemacht!',
        durationSec: 10,
      ),
    );
    final name = recovery
        ? 'Regeneration ${total ~/ 60}'
        : 'Grundlage ${total ~/ 60}';
    return _finish(
      id: 'gen-${category.name}-${total ~/ 60}-${(p * 100).round()}',
      name: name,
      category: category,
      description: recovery
          ? 'Sehr lockeres Kurbeln zur aktiven Erholung.'
          : 'Gleichmäßige Grundlage bei ${_pct(p)} der FTP. Ruhig, rund und ausdauernd.',
      segments: segs,
      cues: cues,
    );
  }
}

class _Plan {
  _Plan(
    this.category,
    this.t,
    this.work,
    this.power,
    this.rest,
    this.reps,
    this.warm,
    this.filler,
    this.cool,
  ) {
    segments = _build();
  }

  final WorkoutCategory category;
  final _Template t;
  final int work, rest, reps, warm, filler, cool;
  final double power;
  late final List<WorkoutSegment> segments;

  static const _under = 0.92;

  List<WorkoutSegment> _build() {
    final s = <WorkoutSegment>[
      WorkoutSegment(
        durationSec: warm,
        powerStart: 0.45,
        powerEnd: 0.72,
        kind: SegmentKind.warmup,
      ),
    ];
    for (var r = 0; r < reps; r++) {
      if (category == WorkoutCategory.overunder) {
        for (var k = 0; k < work ~/ 180; k++) {
          s.add(
            WorkoutSegment(
              durationSec: 120,
              powerStart: _under,
              powerEnd: _under,
              kind: SegmentKind.work,
              cadence: t.cadence,
            ),
          );
          s.add(
            WorkoutSegment(
              durationSec: 60,
              powerStart: power,
              powerEnd: power,
              kind: SegmentKind.work,
              cadence: t.cadence,
            ),
          );
        }
      } else {
        s.add(
          WorkoutSegment(
            durationSec: work,
            powerStart: power,
            powerEnd: power,
            kind: SegmentKind.work,
            cadence: t.cadence,
          ),
        );
      }
      if (r < reps - 1) {
        s.add(
          WorkoutSegment(
            durationSec: rest,
            powerStart: t.restPower,
            powerEnd: t.restPower,
            kind: SegmentKind.recovery,
          ),
        );
      }
    }
    if (filler >= 60) {
      s.add(
        WorkoutSegment(
          durationSec: filler,
          powerStart: 0.62,
          powerEnd: 0.62,
          kind: SegmentKind.work,
        ),
      );
    }
    final coolDur = cool + (filler >= 60 ? 0 : filler);
    s.add(
      WorkoutSegment(
        durationSec: coolDur,
        powerStart: 0.6,
        powerEnd: 0.4,
        kind: SegmentKind.cooldown,
      ),
    );
    return s;
  }

  String get _setName => category == WorkoutCategory.overunder
      ? '$reps×${_shortDuration(work)} (2/1)'
      : '$reps×${_shortDuration(work)}';

  Workout toWorkout(DifficultyScale scale) {
    final tips = workoutTips[category]!;
    final cues = <WorkoutCue>[];
    final effort = category == WorkoutCategory.overunder
        ? 'je 2 Minuten bei ${_pct(_under)} und 1 Minute bei ${_pct(power)}'
        : 'bei ${_pct(power)}';
    cues.add(
      WorkoutCue(
        atSec: 0,
        text:
            'Heute: ${category.label} $reps × ${formatDuration(work)} $effort. '
            'Erst ${formatDuration(warm)} einrollen.',
        durationSec: 15,
      ),
    );
    var at = warm;
    for (var r = 0; r < reps; r++) {
      final last = r == reps - 1;
      final head = reps == 1
          ? 'Los geht es'
          : last
          ? 'Letztes Intervall'
          : 'Intervall ${r + 1} von $reps';
      cues.add(
        WorkoutCue(
          atSec: at,
          text:
              '$head: ${formatDuration(work)} $effort. ${tips[r % tips.length]}',
          durationSec: math.min(15, work),
        ),
      );
      if (work >= 360) {
        cues.add(
          WorkoutCue(
            atSec: at + work ~/ 2,
            text:
                'Halbzeit${reps > 1 ? ' im ${r + 1}. Intervall' : ''}. ${tips[(r + 1) % tips.length]}',
            durationSec: 12,
          ),
        );
      }
      at += work;
      if (!last) {
        cues.add(
          WorkoutCue(
            atSec: at,
            text:
                'Erholung: ${formatDuration(rest)} locker kurbeln.'
                '${r == reps ~/ 2 - 1 && reps >= 4 ? ' Halbzeit geschafft!' : ''}',
            durationSec: math.min(10, rest),
          ),
        );
        at += rest;
      }
    }
    if (filler >= 60) {
      cues.add(
        WorkoutCue(
          atSec: at,
          text:
              'Intervalle geschafft! Jetzt ${formatDuration(filler)} lockere Grundlage.',
          durationSec: 12,
        ),
      );
      at += filler;
      cues.add(
        WorkoutCue(
          atSec: at,
          text: 'Ausfahren. Stark gemacht!',
          durationSec: 10,
        ),
      );
    } else {
      cues.add(
        WorkoutCue(
          atSec: at,
          text: 'Intervalle geschafft! Ausfahren. Stark gemacht!',
          durationSec: 10,
        ),
      );
    }
    final total = segments.fold(0, (a, s) => a + s.durationSec);
    return _finish(
      id: 'gen-${category.name}-${total ~/ 60}-$reps-$work-${(power * 100).round()}',
      name: '${category.label} $_setName',
      category: category,
      description:
          '${formatDuration(warm)} einrollen, dann $reps × ${formatDuration(work)} $effort'
          '${reps > 1 ? ' mit je ${formatDuration(rest)} Pause' : ''}. Individuell für dich erstellt.',
      segments: segments,
      cues: cues,
    );
  }
}

Workout _finish({
  required String id,
  required String name,
  required WorkoutCategory category,
  required String description,
  required List<WorkoutSegment> segments,
  required List<WorkoutCue> cues,
}) {
  final (tss, intensity) = estimateLoad(segments);
  return Workout(
    id: id,
    name: name,
    category: category,
    description: description,
    segments: List.unmodifiable(segments),
    cues: List.unmodifiable(cues),
    source: generatorSource,
    tss: tss,
    intensityFactor: intensity,
  );
}

/// TSS und IF nach Coggan (normierte Leistung über 30-s-Mittel, freie Fahrt
/// zählt mit 60 %), wie in tool/workoutlib.py für die Bibliothek.
(int, double) estimateLoad(List<WorkoutSegment> segments) {
  final ps = <double>[
    for (final s in segments)
      for (var i = 0; i < s.durationSec; i++) s.powerAt(i.toDouble()) ?? 0.6,
  ];
  final n = ps.length;
  if (n == 0) return (0, 0);
  const win = 30;
  double np;
  if (n < win) {
    np = ps.reduce((a, b) => a + b) / n;
  } else {
    var run = 0.0;
    for (var i = 0; i < win; i++) {
      run += ps[i];
    }
    var acc = 0.0, cnt = 0;
    for (var i = win; i <= n; i++) {
      acc += math.pow(run / win, 4);
      cnt++;
      if (i < n) run += ps[i] - ps[i - win];
    }
    np = math.pow(acc / cnt, 0.25).toDouble();
  }
  final tss = (n / 3600 * np * np * 100).round();
  return (tss, double.parse(np.toStringAsFixed(2)));
}
