/// Vorschläge für den Workout Builder: baut aus Trainingsreiz, Dauer, Härte
/// und Aufbau neue Workouts, die sich im Builder weiter bearbeiten lassen.
///
/// Zwei Wege:
/// - **Trainingslehre**: Muster je Kategorie (Blöcke, Pyramiden, 30/15, …),
///   deren Längen, Wiederholungen und Intensitäten durchprobiert werden.
/// - **Bibliothek**: der Hauptteil eines passenden Workouts, mit anderer
///   Rundenzahl und Intensität auf die Angaben zugeschnitten.
///
/// Beide müssen zur Ziel-Stufe passen ([DifficultyScale]) und fahrbar sein
/// ([lowestReserve]).
library;

import 'dart:math' as math;

import '../coach/difficulty.dart';
import '../coach/generator.dart';
import '../workouts/workout.dart';
import 'workout_draft.dart';

enum ProposalHardness {
  easy('Leicht', -1),
  fitting('Passend', 0.3),
  hard('Fordernd', 1.3);

  const ProposalHardness(this.label, this.offset);
  final String label;

  /// Abstand zur eigenen Stufe in der Kategorie.
  final double offset;
}

enum ProposalStyle {
  any('Egal'),
  steady('Gleichmäßig'),
  varied('Abwechslungsreich');

  const ProposalStyle(this.label);
  final String label;
}

class ProposalRequest {
  const ProposalRequest({
    required this.category,
    required this.minutes,
    required this.hardness,
    this.style = ProposalStyle.any,
    required this.ownLevel,
  });

  /// Für eine feste Ziel-Stufe statt eines Abstands zur eigenen.
  ProposalRequest.forLevel({
    required this.category,
    required this.minutes,
    required this.hardness,
    required double targetLevel,
  }) : style = ProposalStyle.any,
       ownLevel = targetLevel - hardness.offset;

  static const minMinutes = 20;
  static const maxMinutes = 240;

  final WorkoutCategory category;
  final int minutes;
  final ProposalHardness hardness;
  final ProposalStyle style;

  /// Eigene Stufe in der Kategorie (1–10, aus dem Trainingsverlauf).
  final double ownLevel;

  /// Bei gleichmäßigen Fahrten folgt die Stufe fast nur aus der Dauer. Die
  /// Härte bestimmt dort deshalb die Leistung, siehe [targetPower].
  bool get isSteady =>
      category == WorkoutCategory.recovery ||
      category == WorkoutCategory.endurance;

  /// Angestrebte mittlere Leistung im Hauptteil (Anteil FTP) bei [isSteady].
  double get targetPower => switch ((category, hardness)) {
    (WorkoutCategory.recovery, ProposalHardness.easy) => 0.45,
    (WorkoutCategory.recovery, ProposalHardness.fitting) => 0.5,
    (WorkoutCategory.recovery, _) => 0.54,
    (_, ProposalHardness.easy) => 0.6,
    (_, ProposalHardness.fitting) => 0.65,
    _ => 0.7,
  };

  double get targetLevel => (ownLevel + hardness.offset).clamp(1.0, 10.0);
}

class WorkoutProposal {
  const WorkoutProposal({
    required this.key,
    required this.draft,
    required this.workout,
    required this.level,
    required this.why,
    this.basedOn,
  });

  /// Erkennt denselben Vorschlag wieder („Andere Vorschläge“).
  final String key;
  final WorkoutDraft draft;
  final Workout workout;
  final double level;

  /// Trainingslehre dahinter, ein bis zwei Sätze.
  final String why;

  /// Name des Bibliotheks-Workouts, falls eines Vorlage war.
  final String? basedOn;

  /// Bleibt für denselben Aufbau immer gleich. So erkennt der Coach
  /// gefahrene und bewertete Vorschläge wieder.
  String get id {
    // FNV-1a, 64 Bit: hashCode ist nicht über Programmstarts hinweg stabil.
    var h = 0xcbf29ce484222325;
    for (final c in key.codeUnits) {
      h = (h ^ c) * 0x100000001b3;
    }
    final hex = [
      h >>> 32,
      h & 0xffffffff,
    ].map((x) => x.toRadixString(16).padLeft(8, '0')).join();
    return 'gen-${workout.category.name}-${workout.durationSec ~/ 60}-$hex';
  }

  /// Der Vorschlag als fahrbares Workout mit eigener [id].
  Workout toGenerated() => Workout(
    id: id,
    name: workout.name,
    category: workout.category,
    description: workout.description,
    segments: workout.segments,
    cues: workout.cues,
    source: generatorSource,
    tss: workout.tss,
    intensityFactor: workout.intensityFactor,
  );
}

// -------------------------------------------------------------- Fahrbarkeit

/// Anaerobe Reserve (W') in Sekunden bei FTP: etwa 19 kJ bei 250 W.
const _reserve = 75.0;

/// Kleinster Rest der anaeroben Reserve (0–1) nach dem W'-Modell: Über FTP
/// wird sie verbraucht, darunter füllt sie sich, je leerer desto schneller.
/// Um 0 ist die Einheit für einen typischen Fahrer nicht zu schaffen.
double lowestReserve(Iterable<WorkoutSegment> segments) {
  var left = _reserve;
  var low = _reserve;
  for (final s in segments) {
    if (s.isFree) continue;
    for (var t = 0; t < s.durationSec; t += 5) {
      final dt = math.min(5, s.durationSec - t);
      final over = s.powerAt(t + dt / 2)! - 1;
      left -= over > 0 ? over * dt : over * dt * (1 - left / _reserve);
      if (left < low) low = left;
    }
  }
  return low / _reserve;
}

const _minReserve = 0.25;

// ------------------------------------------------------------------ Muster

typedef _Variant = ({String title, List<DraftBlock> main});

class _Pattern {
  const _Pattern(this.id, this.why, this.variants, {this.varied = false});
  final String id;
  final String why;
  final bool varied;

  /// Alle Ausprägungen des Hauptteils, höchstens so lang wie angegeben.
  final Iterable<_Variant> Function(int mainSec) variants;
}

DraftStep _work(int sec, double p, {double? to, int? cadence}) => DraftStep(
  durationSec: sec,
  powerStart: p,
  powerEnd: to,
  kind: SegmentKind.work,
  cadence: cadence,
);

DraftStep _rest(int sec, [double p = 0.5]) =>
    DraftStep(durationSec: sec, powerStart: p, kind: SegmentKind.recovery);

DraftBlock _one(DraftStep s) => DraftBlock.single(s);

/// [reps] Runden Arbeit und Pause, ohne Pause nach der letzten.
List<DraftBlock> _rounds(int reps, DraftStep work, DraftStep rest) => [
  if (reps > 1) DraftBlock(repeat: reps - 1, steps: [work, rest]),
  _one(work.duplicate()),
];

int _sumSec(Iterable<DraftBlock> blocks) =>
    blocks.fold(0, (s, b) => s + b.durationSec);

String _short(int sec) => sec < 60
    ? '$sec s'
    : sec % 60 == 0
    ? '${sec ~/ 60} min'
    : '${sec ~/ 60}:${(sec % 60).toString().padLeft(2, '0')} min';

/// Klassische Intervalle: n × gleich lang, gleich hart.
Iterable<_Variant> _classic(
  int mainSec, {
  required List<int> work,
  required List<double> power,
  required int Function(int work) rest,
  required int maxReps,
  int minReps = 2,
  double restPower = 0.5,
  int? cadence,
}) sync* {
  for (final w in work) {
    for (var n = minReps; n <= maxReps; n++) {
      if (n * w + (n - 1) * rest(w) > mainSec) break;
      for (final p in power) {
        yield (
          title: '$n × ${_short(w)}',
          main: _rounds(
            n,
            _work(w, p, cadence: cadence),
            _rest(rest(w), restPower),
          ),
        );
      }
    }
  }
}

/// Unterschiedlich lange Intervalle in fester Reihenfolge.
Iterable<_Variant> _ladder(
  int mainSec, {
  required String name,
  required List<List<int>> minutes,
  required List<double> power,
  required int Function(int workSec) rest,
  int? cadence,
}) sync* {
  for (final m in minutes) {
    for (final p in power) {
      final main = <DraftBlock>[
        for (final (i, x) in m.indexed) ...[
          _one(_work(x, p, cadence: cadence)),
          if (i < m.length - 1) _one(_rest(rest(x))),
        ],
      ];
      if (_sumSec(main) > mainSec) continue;
      final unit = m.every((x) => x % 60 == 0);
      yield (
        title:
            '$name ${m.map((x) => unit ? x ~/ 60 : x).join('-')}'
            '${unit ? ' min' : ' s'}',
        main: main,
      );
    }
  }
}

/// Serien aus kurzen Wechseln, z. B. 3 × (13 × 30/15 s).
Iterable<_Variant> _micro(
  int mainSec, {
  required List<(int on, int off)> pairs,
  required List<int> reps,
  required List<int> sets,
  required List<double> power,
  required int setRest,
  double offPower = 0.5,
}) sync* {
  for (final (on, off) in pairs) {
    for (final n in reps) {
      for (final k in sets) {
        if (k * n * (on + off) + (k - 1) * setRest > mainSec) continue;
        for (final p in power) {
          yield (
            title: k == 1 ? '$n × $on/$off s' : '$k × ($n × $on/$off s)',
            main: [
              for (var i = 0; i < k; i++) ...[
                DraftBlock(
                  repeat: n,
                  steps: [_work(on, p), _rest(off, offPower)],
                ),
                if (i < k - 1) _one(_rest(setRest)),
              ],
            ],
          );
        }
      }
    }
  }
}

/// Runden aus mehreren Arbeitsschritten ohne Pause, mit Pause dazwischen.
Iterable<_Variant> _compound(
  int mainSec, {
  required Iterable<(String, List<DraftStep>)> rounds,
  required List<int> inner,
  required List<int> sets,
  required int setRest,
}) sync* {
  for (final (title, steps) in rounds) {
    final one = steps.fold(0, (s, x) => s + x.durationSec);
    for (final n in inner) {
      for (final k in sets) {
        if (k * n * one + (k - 1) * setRest > mainSec) continue;
        yield (
          title: '${k == 1 ? '' : '$k × '}${_short(n * one)} $title',
          main: [
            for (var i = 0; i < k; i++) ...[
              DraftBlock(
                repeat: n,
                steps: [for (final s in steps) s.duplicate()],
              ),
              if (i < k - 1) _one(_rest(setRest)),
            ],
          ],
        );
      }
    }
  }
}

/// Füllt den ganzen Hauptteil mit gleich langen Runden.
Iterable<_Variant> _fill(
  int mainSec,
  String title,
  Iterable<List<DraftStep>> rounds,
) sync* {
  for (final steps in rounds) {
    final one = steps.fold(0, (s, x) => s + x.durationSec);
    final n = math.min(mainSec ~/ one, DraftLimits.maxRepeat);
    if (n < 1) continue;
    yield (title: title, main: [DraftBlock(repeat: n, steps: steps)]);
  }
}

/// Drei gleich lange Teile, jeder etwas härter.
Iterable<_Variant> _progressive(
  int mainSec,
  List<(double, double, double)> powers, {
  int maxSec = 4 * 3600,
}) sync* {
  for (var third = 300; third * 3 <= math.min(mainSec, maxSec); third += 60) {
    for (final (a, b, c) in powers) {
      yield (
        title: 'progressiv 3 × ${_short(third)}',
        main: [
          for (final p in [a, b, c]) _one(_work(third, p)),
        ],
      );
    }
  }
}

final Map<WorkoutCategory, List<_Pattern>> _patterns = {
  WorkoutCategory.recovery: [
    _Pattern(
      'steady',
      'Unter 55 % FTP fördert Bewegung die Durchblutung, ohne neue '
          'Ermüdung zu setzen.',
      (m) => [
        for (final p in [0.45, 0.5, 0.54])
          (title: 'locker', main: [_one(_work(m, p, cadence: 85))]),
      ],
    ),
    _Pattern(
      'cadence',
      'Kurze Phasen mit hoher Trittfrequenz lockern die Beine, ohne dass '
          'die Leistung steigt.',
      varied: true,
      (m) => _fill(m, 'mit Trittfrequenzspiel', [
        for (final p in [0.45, 0.5, 0.54])
          [_work(240, p, cadence: 85), _work(60, p, cadence: 105)],
      ]),
    ),
  ],
  WorkoutCategory.endurance: [
    _Pattern(
      'steady',
      'Gleichmäßiges Fahren in Zone 2 stärkt Fettstoffwechsel und '
          'Grundlagenausdauer. Entscheidend ist die Dauer, nicht der Druck.',
      (m) => [
        for (final p in [0.6, 0.65, 0.7])
          (title: 'gleichmäßig', main: [_one(_work(m, p, cadence: 90))]),
      ],
    ),
    _Pattern(
      'cadence',
      'Zone 2 mit Trittfrequenz-Übungen: gleicher Ausdauerreiz, dazu ein '
          'ökonomischerer Tritt.',
      varied: true,
      (m) => _fill(m, 'mit Trittfrequenz-Drills', [
        for (final p in [0.6, 0.65, 0.7])
          [_work(480, p, cadence: 85), _work(120, p, cadence: 105)],
      ]),
    ),
    _Pattern(
      'waves',
      'Wellen innerhalb von Zone 2 halten den Kopf wach und bleiben klar '
          'unter der ersten Laktatschwelle.',
      varied: true,
      (m) => _fill(m, 'in Wellen', [
        for (final (a, b) in [(0.58, 0.66), (0.62, 0.72), (0.65, 0.75)])
          [_work(480, a), _work(240, b)],
      ]),
    ),
    _Pattern(
      'progressive',
      'Ruhig beginnen und im letzten Drittel an den oberen Rand von '
          'Zone 2: so fährst du die Ausdauer unter Vorermüdung.',
      varied: true,
      (m) => _progressive(m, const [(0.58, 0.63, 0.68), (0.62, 0.68, 0.75)]),
    ),
  ],
  WorkoutCategory.tempo: [
    _Pattern(
      'blocks',
      'Lange Tempoblöcke erhöhen die Ermüdungsresistenz für stundenlanges, '
          'zügiges Fahren.',
      (m) => _classic(
        m,
        work: const [480, 600, 720, 900, 1200, 1500, 1800],
        power: const [0.78, 0.82, 0.86],
        rest: (_) => 240,
        maxReps: 5,
        cadence: 85,
      ),
    ),
    _Pattern(
      'bursts',
      'Tempo mit kurzen Antritten: wie im hügeligen Gelände musst du das '
          'Laktat bei zügiger Fahrt wieder abbauen.',
      varied: true,
      (m) => _compound(
        m,
        rounds: [
          for (final p in [0.78, 0.82])
            (
              'mit Antritten',
              [_work(285, p, cadence: 85), _work(15, 1.3, cadence: 100)],
            ),
        ],
        inner: const [2, 3, 4, 5],
        sets: const [1, 2, 3, 4],
        setRest: 240,
      ),
    ),
    _Pattern(
      'progressive',
      'Steigerung ohne Pause: Das letzte Drittel trainiert, unter '
          'Vorermüdung Druck zu halten.',
      varied: true,
      (m) => _progressive(m, const [
        (0.76, 0.8, 0.84),
        (0.78, 0.83, 0.88),
      ], maxSec: 5400),
    ),
  ],
  WorkoutCategory.sweetspot: [
    _Pattern(
      'blocks',
      'Bei 88 bis 94 % FTP bekommst du viel Schwellenreiz bei '
          'überschaubarer Ermüdung.',
      (m) => _classic(
        m,
        work: const [360, 480, 600, 720, 900, 1200],
        power: const [0.88, 0.91, 0.94],
        rest: (w) => w <= 600 ? 180 : 300,
        maxReps: 6,
        cadence: 90,
      ),
    ),
    _Pattern(
      'cadence',
      'Gleiche Leistung bei 70 und 95 Umdrehungen: niedrige Trittfrequenz '
          'fordert die Muskeln, hohe das Herz-Kreislauf-System.',
      varied: true,
      (m) => _compound(
        m,
        rounds: [
          for (final p in [0.88, 0.91])
            (
              'mit Kadenzwechsel',
              [_work(180, p, cadence: 70), _work(180, p, cadence: 95)],
            ),
        ],
        inner: const [1, 2, 3],
        sets: const [1, 2, 3, 4, 5],
        setRest: 240,
      ),
    ),
    _Pattern(
      'descending',
      'Der längste Block kommt, solange du frisch bist. Danach werden die '
          'Blöcke kürzer und die Qualität bleibt hoch.',
      varied: true,
      (m) => _ladder(
        m,
        name: 'absteigend',
        minutes: const [
          [300, 240],
          [480, 360, 240],
          [600, 480, 360],
          [720, 540, 360],
          [900, 720, 540],
          [900, 720, 540, 360],
          [1200, 900, 600],
          [1200, 900, 720, 480],
        ],
        power: const [0.88, 0.91, 0.94],
        rest: (_) => 180,
        cadence: 90,
      ),
    ),
  ],
  WorkoutCategory.threshold: [
    _Pattern(
      'blocks',
      'Zeit nahe der FTP verbessert den Laktatabbau und verlängert die '
          'Dauer, die du deine Schwelle halten kannst.',
      (m) => _classic(
        m,
        work: const [300, 360, 480, 600, 720, 900, 1200],
        power: const [0.95, 0.98, 1.0],
        rest: (w) => math.min(300, math.max(180, w ~/ 2)),
        maxReps: 6,
        cadence: 90,
      ),
    ),
    _Pattern(
      'cruise',
      'Kurze Pausen von einer Minute halten den Stoffwechsel an der '
          'Schwelle, die Beine bekommen trotzdem kleine Auszeiten.',
      (m) => _classic(
        m,
        work: const [180, 240, 300, 360],
        power: const [0.96, 1.0],
        rest: (_) => 60,
        minReps: 4,
        maxReps: 10,
        cadence: 90,
      ),
    ),
    _Pattern(
      'descending',
      'Lange Schwellenblöcke zuerst, kürzere am Ende: viel Zeit an der '
          'Schwelle, obwohl die Ermüdung steigt.',
      varied: true,
      (m) => _ladder(
        m,
        name: 'absteigend',
        minutes: const [
          [360, 300, 240],
          [480, 360, 240],
          [600, 480, 360],
          [720, 600, 480],
          [720, 600, 480, 360],
          [900, 720, 540, 360],
        ],
        power: const [0.95, 0.98, 1.0],
        rest: (_) => 240,
        cadence: 90,
      ),
    ),
  ],
  WorkoutCategory.overunder: [
    for (final (id, under, over, title, why) in [
      (
        'long',
        120,
        60,
        '(2/1)',
        'Über der Schwelle sammelst du Laktat, knapp darunter lernst du, es '
            'unter Druck wieder abzubauen.',
      ),
      (
        'short',
        60,
        60,
        '(1/1)',
        'Schnelle Wechsel um die Schwelle, wie am Berg mit wechselnder '
            'Steigung.',
      ),
      (
        'spikes',
        210,
        30,
        '(3:30/0:30)',
        'Lange Unter-Phasen mit kurzen, harten Spitzen: wie Attacken, nach '
            'denen das Tempo hoch bleibt.',
      ),
    ])
      _Pattern(
        id,
        why,
        varied: true,
        (m) => _compound(
          m,
          rounds: [
            for (final (a, b) in [(0.9, 1.05), (0.92, 1.08), (0.94, 1.1)])
              (
                title,
                [
                  _work(under, a, cadence: 90),
                  _work(over, id == 'spikes' ? b + 0.1 : b, cadence: 95),
                ],
              ),
          ],
          inner: id == 'short' ? const [3, 4, 5, 6] : const [2, 3, 4],
          sets: const [1, 2, 3, 4, 5],
          setRest: 300,
        ),
      ),
  ],
  WorkoutCategory.vo2max: [
    _Pattern(
      'classic',
      'Intervalle von zwei bis fünf Minuten bringen dich nahe an die '
          'maximale Sauerstoffaufnahme. Pause etwa so lang wie die Belastung.',
      (m) => _classic(
        m,
        work: const [120, 150, 180, 240, 300],
        power: const [1.08, 1.12, 1.16, 1.2],
        rest: (w) => w,
        minReps: 3,
        maxReps: 8,
        cadence: 100,
      ),
    ),
    _Pattern(
      'micro',
      'Kurze Wechsel mit knappen Pausen: Die Sauerstoffaufnahme bleibt '
          'hoch, obwohl sich jedes Intervall einzeln machbar anfühlt.',
      varied: true,
      (m) => _micro(
        m,
        pairs: const [(30, 15), (40, 20), (30, 30)],
        reps: const [6, 8, 10, 13],
        sets: const [2, 3, 4],
        power: const [1.12, 1.18, 1.24],
        setRest: 180,
      ),
    ),
    _Pattern(
      'pyramid',
      'Die Pyramide steigert die Belastungsdauer bis zur Mitte und wird '
          'dann wieder kürzer. Das hält die Intensität bis zum Schluss hoch.',
      varied: true,
      (m) => _ladder(
        m,
        name: 'Pyramide',
        minutes: const [
          [60, 120, 180, 120, 60],
          [60, 120, 180, 180, 120, 60],
          [120, 180, 240, 180, 120],
          [60, 120, 180, 240, 180, 120, 60],
        ],
        power: const [1.08, 1.12, 1.16],
        rest: (w) => w,
        cadence: 100,
      ),
    ),
  ],
  WorkoutCategory.anaerobic: [
    _Pattern(
      'classic',
      'Harte 30 bis 90 Sekunden mit mindestens dreifacher Pause trainieren '
          'die anaerobe Kapazität. Die Pause sichert die Qualität.',
      (m) => _classic(
        m,
        work: const [30, 45, 60, 90],
        power: const [1.3, 1.4, 1.5],
        rest: (w) => math.max(120, w * 3),
        minReps: 3,
        maxReps: 10,
      ),
    ),
    _Pattern(
      'pyramid',
      'Wechselnde Längen fordern die anaerobe Kapazität ohne Routine, wie '
          'Attacken im Rennen.',
      varied: true,
      (m) => _ladder(
        m,
        name: 'Pyramide',
        minutes: const [
          [30, 45, 30],
          [30, 45, 60, 45, 30],
          [30, 45, 60, 75, 60, 45, 30],
          [30, 45, 60, 75, 90, 75, 60, 45, 30],
        ],
        power: const [1.3, 1.4, 1.5],
        rest: (w) => math.max(120, w * 3),
      ),
    ),
    _Pattern(
      'micro',
      'Kurze, sehr harte Wechsel in Serien: Die Reserve wird Runde für '
          'Runde kleiner, die lange Serienpause füllt sie wieder auf.',
      varied: true,
      (m) => _micro(
        m,
        pairs: const [(20, 20), (20, 40), (30, 60)],
        reps: const [4, 5, 6, 8],
        sets: const [2, 3, 4],
        power: const [1.3, 1.4, 1.5],
        setRest: 300,
      ),
    ),
  ],
  WorkoutCategory.sprint: [
    _Pattern(
      'classic',
      'Maximale Antritte mit voller Erholung schulen Nervensystem und '
          'Schnellkraft. Müde Sprints bringen wenig.',
      (m) => _classic(
        m,
        work: const [10, 15, 20, 30],
        power: const [1.6, 1.8, 2.0],
        rest: (_) => 240,
        restPower: 0.55,
        minReps: 3,
        maxReps: 12,
      ),
    ),
    _Pattern(
      'clusters',
      'Mehrere Antritte kurz nacheinander, dann lange Pause: wie im Finale, '
          'wenn mehr als ein Sprint zählt.',
      varied: true,
      (m) => _micro(
        m,
        pairs: const [(10, 50), (15, 75), (20, 100)],
        reps: const [3, 4],
        sets: const [2, 3, 4, 5],
        power: const [1.6, 1.8, 2.0],
        setRest: 300,
        offPower: 0.55,
      ),
    ),
  ],
};

// ----------------------------------------------------------------- Auswahl

class _Candidate {
  _Candidate({
    required this.key,
    required this.group,
    required this.title,
    required this.main,
    required this.level,
    required this.off,
    required this.score,
    required this.why,
    this.basedOn,
  });
  final String key;

  /// Aus jeder Gruppe (Muster oder Vorlage) kommt höchstens ein Vorschlag.
  final String group;
  final String title;
  final List<DraftBlock> main;
  final double level;

  /// Abstand zur gewünschten Härte.
  final double off;
  final double score;
  final String why;
  final String? basedOn;
}

class ProposalEngine {
  ProposalEngine(this.library, {DifficultyScale? scale})
    : scale = scale ?? DifficultyScale.fromWorkouts(library);

  final List<Workout> library;
  final DifficultyScale scale;

  /// Mehr als so viele Stufen daneben ist kein brauchbarer Vorschlag, wenn
  /// es bessere gibt.
  static const _tolerance = 1.0;

  /// Bis zu vier Vorschläge, zwei aus der Trainingslehre und zwei nach
  /// Vorlagen, soweit vorhanden. [exclude] enthält die `key`s schon
  /// gezeigter; sind alle verbraucht, ist die Liste leer.
  List<WorkoutProposal> propose(
    ProposalRequest r, {
    Set<String> exclude = const {},
  }) {
    final frame = _Frame.of(r);
    final theory = _pick(_theory(r, frame), exclude);
    final templates = _pick(_templates(r, frame), {
      ...exclude,
      for (final c in theory) c.key,
    });
    final nTheory = math.max(2, 4 - templates.length);
    final nTemplates = math.max(2, 4 - theory.length);
    return [
      for (final c in [...theory.take(nTheory), ...templates.take(nTemplates)])
        _finish(c, r, frame),
    ];
  }

  /// Der beste Kandidat jeder Gruppe, beste zuerst.
  List<_Candidate> _pick(List<_Candidate> all, Set<String> exclude) {
    if (all.isEmpty) return const [];
    final limit = all.map((c) => c.off).reduce(math.min) + _tolerance;
    final best = <String, _Candidate>{};
    for (final c in all) {
      if (exclude.contains(c.key) || c.off > limit) continue;
      final b = best[c.group];
      if (b == null || c.score < b.score) best[c.group] = c;
    }
    final sorted = best.values.toList()
      ..sort((a, b) => a.score.compareTo(b.score));
    // Verschiedene Vorlagen können denselben Hauptteil haben.
    final keys = <String>{};
    return [
      for (final c in sorted)
        if (keys.add(c.key)) c,
    ];
  }

  List<_Candidate> _theory(ProposalRequest r, _Frame f) {
    final all = _patterns[r.category] ?? const <_Pattern>[];
    var patterns = [
      for (final p in all)
        if (r.style == ProposalStyle.any ||
            p.varied == (r.style == ProposalStyle.varied))
          p,
    ];
    // Over-Under ist z. B. immer abwechslungsreich.
    if (patterns.isEmpty) patterns = all;
    return [
      for (final p in patterns)
        for (final v in p.variants(f.mainSec))
          ?_rate(r, f, group: p.id, title: v.title, main: v.main, why: p.why),
    ];
  }

  List<_Candidate> _templates(ProposalRequest r, _Frame f) {
    final out = <_Candidate>[];
    for (final w in library) {
      if (w.category != r.category || w.segments.any((s) => s.isFree)) {
        continue;
      }
      final blocks = _mainOf(w);
      if (blocks.isEmpty) continue;
      if (r.style != ProposalStyle.any &&
          _isVaried(blocks) != (r.style == ProposalStyle.varied)) {
        continue;
      }
      // Die Serie mit den meisten Runden bestimmt die Länge.
      var longest = 0;
      for (var i = 1; i < blocks.length; i++) {
        if (blocks[i].repeat > blocks[longest].repeat) longest = i;
      }
      final reps = blocks[longest].repeat;
      for (final n
          in reps == 1
              ? const [1]
              : [for (var n = math.max(2, reps - 3); n <= reps + 3; n++) n]) {
        final resized = [
          for (final (i, b) in blocks.indexed)
            i == longest ? b.copyWith(repeat: n) : b,
        ];
        final sec = _sumSec(resized);
        // Zu kurz: Es bliebe fast nur Füllzeit.
        if (sec > f.mainSec || sec < f.mainSec * 0.5) continue;
        for (final scale in const [0.96, 0.98, 1.0, 1.02, 1.04]) {
          final c = _rate(
            r,
            f,
            group: w.id,
            title: _describe(resized),
            main: scale == 1 ? resized : _scaled(resized, scale),
            why: _categoryWhy[r.category]!,
            basedOn: w.name,
            // Lieber nah an der erprobten Vorlage bleiben.
            penalty: 0.1 * (n - reps).abs() + 5 * (scale - 1).abs(),
          );
          if (c != null) out.add(c);
        }
      }
    }
    return out;
  }

  _Candidate? _rate(
    ProposalRequest r,
    _Frame f, {
    required String group,
    required String title,
    required List<DraftBlock> main,
    required String why,
    String? basedOn,
    double penalty = 0,
  }) {
    final segments = _segments(main);
    final sec = _sumSec(main);
    if (sec > f.mainSec) return null;
    final level = scale.levelForStress(
      r.category,
      workStressOf(r.category, segments, f.totalSec),
    );
    if (_stimulusSec(r.category, segments) == 0) return null;
    if (lowestReserve(segments) < _minReserve) return null;
    final double off;
    if (r.isSteady) {
      var top = 0.0, work = 0.0;
      for (final s in segments) {
        top = math.max(top, math.max(s.powerStart!, s.powerEnd!));
        work += (s.powerStart! + s.powerEnd!) / 2 * s.durationSec;
      }
      // Locker bleibt locker, und der Hauptteil füllt die Zeit.
      if (top > (r.category == WorkoutCategory.recovery ? 0.55 : 0.8) ||
          f.mainSec - sec > math.max(300, f.mainSec * 0.15)) {
        return null;
      }
      // 5 % FTP daneben wiegen so viel wie eine Stufe.
      off = (work / sec - r.targetPower).abs() * 20;
    } else {
      off = (level - r.targetLevel).abs();
    }
    // Bei hoher Intensität zählt Qualität, der Rest ist lockere Grundlage.
    final fillWeight = _intense.contains(r.category) ? 0.3 : 1.0;
    final score = off + fillWeight * (f.mainSec - sec) / f.mainSec + penalty;
    return _Candidate(
      key: _signature(segments),
      group: group,
      title: title,
      main: main,
      level: level,
      off: off,
      score: score,
      why: why,
      basedOn: basedOn,
    );
  }

  WorkoutProposal _finish(_Candidate c, ProposalRequest r, _Frame f) {
    final label = r.category.label;
    final blocks = _withCues(r.category, f.wrap(c.main));
    final stimulus = _stimulusSec(r.category, _segments(c.main));
    final base = c.basedOn;
    final draft = WorkoutDraft(
      id: 'proposal',
      // Namen mit Zahlen („5×2 min“) stimmen nach dem Anpassen nicht mehr.
      name: base == null || base.contains(RegExp(r'\d'))
          ? '$label ${c.title}'
          : '$base (${r.minutes} min)',
      category: r.category,
      description: [
        c.why,
        if (!r.isSteady) 'Zeit im Zielbereich: ${formatDuration(stimulus)}.',
        if (base != null) 'Aufgebaut nach „$base“ aus der Bibliothek.',
      ].join(' '),
      blocks: blocks,
    );
    final workout = draft.build();
    return WorkoutProposal(
      key: c.key,
      draft: draft,
      workout: workout,
      level: scale.level(workout),
      why: draft.description,
      basedOn: base,
    );
  }
}

/// Kurzbeschreibung des Hauptteils, z. B. „5 × 3 min“.
String _describe(List<DraftBlock> main) {
  final work = [
    for (final s in _segments(main))
      if (s.kind == SegmentKind.work) s,
  ];
  final lengths = {for (final s in work) s.durationSec};
  if (lengths.length != 1) return 'gemischt';
  final d = _short(lengths.single);
  return work.length == 1 ? d : '${work.length} × $d';
}

/// Der Trainingsreiz einer Kategorie, für Vorschläge nach Vorlage.
const _categoryWhy = {
  WorkoutCategory.recovery:
      'Lockere Bewegung fördert die Durchblutung, ohne neue Ermüdung zu '
      'setzen.',
  WorkoutCategory.endurance:
      'Zone 2 stärkt Fettstoffwechsel und Grundlagenausdauer.',
  WorkoutCategory.tempo:
      'Tempo erhöht die Ermüdungsresistenz für langes, zügiges Fahren.',
  WorkoutCategory.sweetspot:
      'Knapp unter der Schwelle: viel Reiz für die FTP bei überschaubarer '
      'Ermüdung.',
  WorkoutCategory.threshold:
      'Zeit nahe der FTP verlängert die Dauer, die du deine Schwelle '
      'halten kannst.',
  WorkoutCategory.overunder:
      'Wechsel über und unter der Schwelle trainieren den Laktatabbau '
      'unter Druck.',
  WorkoutCategory.vo2max:
      'Harte Intervalle über der Schwelle steigern die maximale '
      'Sauerstoffaufnahme.',
  WorkoutCategory.anaerobic:
      'Kurze, sehr harte Belastungen trainieren die anaerobe Kapazität.',
  WorkoutCategory.sprint:
      'Maximale Antritte schulen Nervensystem und Schnellkraft.',
};

const _intense = {
  WorkoutCategory.vo2max,
  WorkoutCategory.anaerobic,
  WorkoutCategory.sprint,
};

List<WorkoutSegment> _segments(List<DraftBlock> blocks) => [
  for (final b in blocks)
    for (var i = 0; i < b.repeat; i++)
      for (final s in b.steps) s.toSegment(),
];

String _signature(List<WorkoutSegment> segments) => segments
    .map((s) => '${s.durationSec}@${s.powerStart}-${s.powerEnd}/${s.cadence}')
    .join(',');

int _stimulusSec(WorkoutCategory c, List<WorkoutSegment> segments) {
  final floor = zoneFloor[c]!;
  return segments
      .where((s) => (s.powerStart! + s.powerEnd!) / 2 >= floor - 1e-9)
      .fold(0, (sum, s) => sum + s.durationSec);
}

/// Hauptteil ohne Auf- und Abwärmen, Wiederholungen als Serien.
List<DraftBlock> _mainOf(Workout w) {
  var a = 0;
  var b = w.segments.length;
  while (a < b && w.segments[a].kind == SegmentKind.warmup) {
    a++;
  }
  while (b > a && w.segments[b - 1].kind == SegmentKind.cooldown) {
    b--;
  }
  return foldSeries([
    for (final s in w.segments.sublist(a, b))
      DraftStep(
        durationSec: s.durationSec,
        powerStart: s.powerStart!,
        powerEnd: s.powerEnd,
        kind: s.kind,
        cadence: s.cadence,
      ),
  ]);
}

/// Mehr als eine Art von Belastung, nach Dauer, Leistung oder Trittfrequenz.
bool _isVaried(List<DraftBlock> blocks) {
  final kinds = <(int, int, int, int?)>{
    for (final b in blocks)
      for (final s in b.steps)
        if (s.kind == SegmentKind.work)
          (
            s.durationSec,
            (s.powerStart * 100).round(),
            (s.powerEnd * 100).round(),
            s.cadence,
          ),
  };
  return kinds.length > 1;
}

/// Nur die Belastungen, Pausen bleiben locker.
List<DraftBlock> _scaled(List<DraftBlock> blocks, double f) {
  double p(double x) => (x * f * 100).round() / 100;
  return [
    for (final b in blocks)
      b.copyWith(
        steps: [
          for (final s in b.steps)
            s.kind == SegmentKind.work
                ? s.copyWith(
                    powerStart: p(s.powerStart),
                    powerEnd: p(s.powerEnd),
                  )
                : s,
        ],
      ),
  ];
}

/// Auf- und Abwärmen passend zu Dauer und Intensität.
class _Frame {
  _Frame(
    this.totalSec,
    this.warmSec,
    this.coolSec,
    this.openers,
    this.easy,
    this.fillPower,
  );

  factory _Frame.of(ProposalRequest r) {
    final minutes = r.minutes.clamp(
      ProposalRequest.minMinutes,
      ProposalRequest.maxMinutes,
    );
    final easy = r.isSteady;
    final (warm, cool) = minutes < 30
        ? (300, 180)
        : minutes < 45
        ? (420, 240)
        : (600, easy ? 300 : 420);
    return _Frame(
      minutes * 60,
      warm,
      cool,
      minutes >= 45 &&
          (_intense.contains(r.category) ||
              r.category == WorkoutCategory.threshold),
      easy,
      r.category == WorkoutCategory.recovery ? 0.5 : 0.6,
    );
  }

  final int totalSec;
  final int warmSec;
  final int coolSec;

  /// Drei kurze Aktivierungen vor harten Intervallen.
  final bool openers;
  final bool easy;

  /// Leistung der lockeren Fahrt, die übrige Zeit füllt.
  final double fillPower;

  static const _openerSec = 3 * (30 + 60);

  int get mainSec => totalSec - warmSec - coolSec - (openers ? _openerSec : 0);

  List<DraftBlock> wrap(List<DraftBlock> main) {
    final left = mainSec - _sumSec(main);
    final filler = left >= 120 ? left : 0;
    return [
      _one(
        DraftStep(
          durationSec: warmSec,
          powerStart: 0.4,
          powerEnd: easy ? 0.55 : 0.7,
          kind: SegmentKind.warmup,
        ),
      ),
      if (openers)
        DraftBlock(
          repeat: 3,
          steps: [
            DraftStep(
              durationSec: 30,
              powerStart: 1.0,
              kind: SegmentKind.warmup,
              cadence: 100,
            ),
            DraftStep(
              durationSec: 60,
              powerStart: 0.5,
              kind: SegmentKind.warmup,
            ),
          ],
        ),
      ...main,
      if (filler > 0) _one(_work(filler, fillPower)),
      _one(
        DraftStep(
          durationSec: coolSec + left - filler,
          powerStart: 0.55,
          powerEnd: 0.4,
          kind: SegmentKind.cooldown,
        ),
      ),
    ];
  }
}

// ---------------------------------------------------------------- Hinweise

String _pct(double p) => '${(p * 100).round()} %';

String _power(DraftStep s) => s.isRamp
    ? 'von ${_pct(s.powerStart)} auf ${_pct(s.powerEnd)}'
    : 'bei ${_pct(s.powerStart)}';

String _announce(DraftBlock b) {
  final s = b.steps.first;
  if (b.repeat > 1 && b.steps.length > 1) {
    final parts = b.steps
        .map((x) => '${_short(x.durationSec)} ${_power(x)}')
        .join(', ');
    return 'Gleich ${b.repeat} Runden: $parts.';
  }
  return 'Gleich ${formatDuration(s.durationSec)} ${_power(s)}.';
}

/// Texte für die Fahrt. Ein Schritt in einer Serie zeigt seinen Hinweis in
/// jeder Runde, daher sind sie allgemein gehalten; kurze Schritte bekommen
/// keinen und werden stattdessen vorher angekündigt.
List<DraftBlock> _withCues(WorkoutCategory c, List<DraftBlock> blocks) {
  final tips = workoutTips[c]!;
  var tip = 0;
  String nextTip() => tips[tip++ % tips.length];
  const length = 12;

  DraftStep cue(DraftStep s, DraftBlock block, DraftBlock? next) {
    final d = s.durationSec;
    final cues = <DraftCue>[];
    if (d >= 60) {
      final easy = s.kind == SegmentKind.work && s.powerStart <= 0.6;
      final text = switch (s.kind) {
        SegmentKind.warmup =>
          block.series
              ? null
              : 'Heute ${c.label}. Erst ${formatDuration(d)} einrollen.',
        SegmentKind.cooldown => 'Ausfahren. Stark gemacht!',
        SegmentKind.recovery => 'Locker kurbeln und durchatmen.',
        _ =>
          easy &&
                  c != WorkoutCategory.recovery &&
                  c != WorkoutCategory.endurance
              ? 'Der harte Teil ist geschafft. Jetzt lockere Grundlage.'
              : '${formatDuration(d)} ${_power(s)}. ${nextTip()}',
      };
      if (text != null) cues.add(DraftCue(text: text, durationSec: length));
      // Lange Blöcke: etwa alle zehn Minuten ein Hinweis.
      if (s.kind == SegmentKind.work && d >= 360) {
        final n = math.max(2, (d / 600).round());
        for (var i = 1; i < n; i++) {
          cues.add(
            DraftCue(
              offsetSec: d * i ~/ n,
              text: n == 2 ? 'Halbzeit. ${nextTip()}' : nextTip(),
              durationSec: length,
            ),
          );
        }
      }
    }
    // Ankündigung nur am Ende einzelner Schritte, sonst käme sie jede Runde.
    if (!block.series &&
        d >= 60 &&
        next != null &&
        next.steps.first.kind == SegmentKind.work &&
        next.steps.first.powerStart > 0.6) {
      cues.add(
        DraftCue(
          offsetSec: d - length,
          text: _announce(next),
          durationSec: length,
        ),
      );
    }
    return s.copyWith(cues: cues);
  }

  return [
    for (final (i, b) in blocks.indexed)
      b.copyWith(
        steps: [
          for (final s in b.steps)
            cue(s, b, i + 1 < blocks.length ? blocks[i + 1] : null),
        ],
      ),
  ];
}
