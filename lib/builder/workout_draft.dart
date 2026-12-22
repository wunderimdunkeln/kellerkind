/// Editable form of a self-built workout.
///
/// A draft keeps what the rider typed (steps and interval series), so a
/// saved workout can be edited again later. [WorkoutDraft.build] turns it
/// into a plain [Workout], which library, player and export use like any
/// other. All classes are immutable; the editor replaces them.
library;

import 'dart:math' as math;

import '../coach/difficulty.dart';
import '../coach/generator.dart';
import '../workouts/workout.dart';

/// Source of all self-built workouts, shown as filter in the library.
const customWorkoutSource = WorkoutSource(
  name: 'Selbst gebaut',
  url: '',
  license: '',
  attribution: '',
);

/// Limits of the input fields.
abstract final class DraftLimits {
  static const minStepSec = 5;
  static const maxStepSec = 6 * 3600;
  static const minPower = 0.2;
  static const maxPower = 3.0;
  static const minCadence = 30;
  static const maxCadence = 150;
  static const minRepeat = 1;
  static const maxRepeat = 50;
}

int _uid = 0;

/// Text shown [offsetSec] seconds after the step begins.
class DraftCue {
  const DraftCue({this.offsetSec = 0, this.text = '', this.durationSec = 12});

  final int offsetSec;
  final String text;
  final int durationSec;

  DraftCue copyWith({int? offsetSec, String? text}) => DraftCue(
    offsetSec: offsetSec ?? this.offsetSec,
    text: text ?? this.text,
    durationSec: durationSec,
  );

  Map<String, Object?> toJson() => {
    'offsetSec': offsetSec,
    'text': text,
    'durationSec': durationSec,
  };

  factory DraftCue.fromJson(Map<String, dynamic> j) => DraftCue(
    offsetSec: (j['offsetSec'] as num?)?.toInt() ?? 0,
    text: j['text'] as String? ?? '',
    durationSec: (j['durationSec'] as num?)?.toInt() ?? 12,
  );
}

/// One step: a steady block, a ramp or free riding.
class DraftStep {
  DraftStep({
    int? uid,
    required this.durationSec,
    required this.powerStart,
    double? powerEnd,
    required this.kind,
    this.cadence,
    this.cues = const [],
  }) : uid = uid ?? _uid++,
       powerEnd = powerEnd ?? powerStart;

  factory DraftStep.of(SegmentKind kind) => switch (kind) {
    SegmentKind.warmup => DraftStep(
      durationSec: 600,
      powerStart: 0.45,
      powerEnd: 0.75,
      kind: kind,
    ),
    SegmentKind.work => DraftStep(
      durationSec: 480,
      powerStart: 0.9,
      kind: kind,
    ),
    SegmentKind.recovery => DraftStep(
      durationSec: 240,
      powerStart: 0.55,
      kind: kind,
    ),
    SegmentKind.cooldown => DraftStep(
      durationSec: 480,
      powerStart: 0.6,
      powerEnd: 0.4,
      kind: kind,
    ),
    // Powers are only used once the rider changes the kind.
    SegmentKind.free => DraftStep(
      durationSec: 300,
      powerStart: 0.6,
      kind: kind,
    ),
  };

  /// Identity while editing, not saved.
  final int uid;
  final int durationSec;

  /// Fractions of FTP. Ignored for free riding.
  final double powerStart;
  final double powerEnd;
  final SegmentKind kind;
  final int? cadence;
  final List<DraftCue> cues;

  bool get isFree => kind == SegmentKind.free;
  bool get isRamp => !isFree && powerStart != powerEnd;

  DraftStep copyWith({
    int? durationSec,
    double? powerStart,
    double? powerEnd,
    SegmentKind? kind,
    int? Function()? cadence,
    List<DraftCue>? cues,
  }) => DraftStep(
    uid: uid,
    durationSec: durationSec ?? this.durationSec,
    powerStart: powerStart ?? this.powerStart,
    powerEnd: powerEnd ?? this.powerEnd,
    kind: kind ?? this.kind,
    cadence: cadence == null ? this.cadence : cadence(),
    cues: cues ?? this.cues,
  );

  /// Same content with a new identity.
  DraftStep duplicate() => DraftStep(
    durationSec: durationSec,
    powerStart: powerStart,
    powerEnd: powerEnd,
    kind: kind,
    cadence: cadence,
    cues: cues,
  );

  WorkoutSegment toSegment() => WorkoutSegment(
    durationSec: durationSec,
    powerStart: isFree ? null : powerStart,
    powerEnd: isFree ? null : powerEnd,
    kind: kind,
    cadence: cadence,
  );

  Map<String, Object?> toJson() => {
    'durationSec': durationSec,
    'powerStart': powerStart,
    'powerEnd': powerEnd,
    'kind': kind.name,
    'cadence': ?cadence,
    if (cues.isNotEmpty) 'cues': [for (final c in cues) c.toJson()],
  };

  factory DraftStep.fromJson(Map<String, dynamic> j) {
    final d = (j['durationSec'] as num).toInt();
    if (d <= 0) throw FormatException('Schrittdauer muss > 0 sein: $d');
    return DraftStep(
      durationSec: d,
      powerStart: (j['powerStart'] as num).toDouble(),
      powerEnd: (j['powerEnd'] as num?)?.toDouble(),
      kind: SegmentKind.values.byName(j['kind'] as String),
      cadence: (j['cadence'] as num?)?.toInt(),
      cues: [
        for (final c in j['cues'] as List? ?? const [])
          DraftCue.fromJson(c as Map<String, dynamic>),
      ],
    );
  }
}

/// A single step, or several steps ridden [repeat] times in a row.
class DraftBlock {
  DraftBlock({int? uid, this.repeat = 1, required this.steps, bool? series})
    : uid = uid ?? _uid++,
      series = series ?? (repeat > 1 || steps.length > 1);

  DraftBlock.single(DraftStep step) : this(steps: [step]);

  /// Interval plus recovery, three times.
  factory DraftBlock.intervals() => DraftBlock(
    repeat: 3,
    steps: [DraftStep.of(SegmentKind.work), DraftStep.of(SegmentKind.recovery)],
  );

  final int uid;
  final int repeat;
  final List<DraftStep> steps;

  /// Shown as a series, even while it is down to one step or repetition.
  final bool series;

  int get durationSec => repeat * steps.fold(0, (s, x) => s + x.durationSec);

  DraftBlock copyWith({int? repeat, List<DraftStep>? steps}) => DraftBlock(
    uid: uid,
    repeat: repeat ?? this.repeat,
    steps: steps ?? this.steps,
    series: series,
  );

  DraftBlock duplicate() => DraftBlock(
    repeat: repeat,
    steps: [for (final s in steps) s.duplicate()],
    series: series,
  );

  Map<String, Object?> toJson() => {
    'repeat': repeat,
    'series': series,
    'steps': [for (final s in steps) s.toJson()],
  };

  factory DraftBlock.fromJson(Map<String, dynamic> j) {
    final steps = [
      for (final s in j['steps'] as List)
        DraftStep.fromJson(s as Map<String, dynamic>),
    ];
    if (steps.isEmpty) throw const FormatException('Block ohne Schritte');
    return DraftBlock(
      repeat: math.max(1, (j['repeat'] as num?)?.toInt() ?? 1),
      steps: steps,
      series: j['series'] as bool?,
    );
  }
}

class WorkoutDraft {
  const WorkoutDraft({
    required this.id,
    this.name = '',
    this.description = '',
    this.category,
    this.generated = false,
    required this.blocks,
  });

  /// Warm-up and cool-down, ready for intervals in between.
  factory WorkoutDraft.empty(String id) => WorkoutDraft(
    id: id,
    blocks: [
      DraftBlock.single(DraftStep.of(SegmentKind.warmup)),
      DraftBlock.single(DraftStep.of(SegmentKind.cooldown)),
    ],
  );

  /// Copy of any workout as a starting point. Cues move into the step they
  /// appear in; identical neighbouring rounds become a series.
  factory WorkoutDraft.from(Workout w, {required String id}) {
    final steps = <DraftStep>[];
    var start = 0;
    for (final (i, s) in w.segments.indexed) {
      final end = start + s.durationSec;
      final last = i == w.segments.length - 1;
      steps.add(
        DraftStep(
          durationSec: s.durationSec,
          powerStart: s.powerStart ?? 0.6,
          powerEnd: s.powerEnd,
          kind: s.isFree
              ? SegmentKind.free
              : s.kind == SegmentKind.free
              ? SegmentKind.work
              : s.kind,
          cadence: s.cadence,
          cues: [
            for (final c in w.cues)
              if (c.atSec >= start && (c.atSec < end || last))
                DraftCue(
                  offsetSec: c.atSec - start,
                  text: c.text,
                  durationSec: c.durationSec,
                ),
          ],
        ),
      );
      start = end;
    }
    return WorkoutDraft(
      id: id,
      name: '${w.name} (Kopie)',
      description: w.description,
      // Self-built tests are not evaluated, so they get a normal category.
      category: w.category == WorkoutCategory.test ? null : w.category,
      blocks: foldSeries(steps),
    );
  }

  /// A generated workout as it goes into the library: same id and name, so
  /// the training history still finds it.
  factory WorkoutDraft.ofGenerated(Workout w) {
    final d = WorkoutDraft.from(w, id: w.id);
    return WorkoutDraft(
      id: w.id,
      name: w.name,
      description: d.description,
      category: d.category,
      generated: true,
      blocks: d.blocks,
    );
  }

  final String id;
  final String name;
  final String description;

  /// Null: derived from the steps, see [suggestedCategory].
  final WorkoutCategory? category;

  /// Made by the generator, not by the rider. Only changes the source.
  final bool generated;
  final List<DraftBlock> blocks;

  WorkoutDraft copyWith({
    String? name,
    String? description,
    WorkoutCategory? Function()? category,
    List<DraftBlock>? blocks,
  }) => WorkoutDraft(
    id: id,
    name: name ?? this.name,
    description: description ?? this.description,
    category: category == null ? this.category : category(),
    generated: generated,
    blocks: blocks ?? this.blocks,
  );

  /// All steps in riding order, series unrolled.
  Iterable<DraftStep> get ridden sync* {
    for (final b in blocks) {
      for (var i = 0; i < b.repeat; i++) {
        yield* b.steps;
      }
    }
  }

  WorkoutCategory get suggestedCategory =>
      suggestCategory([for (final s in ridden) s.toSegment()]);

  Workout build() {
    final segments = <WorkoutSegment>[];
    final raw = <WorkoutCue>[];
    var t = 0;
    for (final s in ridden) {
      segments.add(s.toSegment());
      for (final c in s.cues) {
        final text = c.text.trim();
        if (text.isEmpty) continue;
        // A step may have been shortened after the cue was written.
        final latest = math.max(0, s.durationSec - c.durationSec);
        raw.add(
          WorkoutCue(
            atSec: t + math.min(c.offsetSec, latest),
            text: text,
            durationSec: c.durationSec,
          ),
        );
      }
      t += s.durationSec;
    }
    raw.sort((a, b) => a.atSec.compareTo(b.atSec));
    // Cues never overlap: each ends when the next begins.
    final cues = <WorkoutCue>[];
    for (final (i, c) in raw.indexed) {
      final end = i + 1 < raw.length ? raw[i + 1].atSec : t;
      final d = math.min(c.durationSec, end - c.atSec);
      if (d > 0) {
        cues.add(WorkoutCue(atSec: c.atSec, text: c.text, durationSec: d));
      }
    }
    final (tss, intensity) = estimateLoad(segments);
    return Workout(
      id: id,
      name: name.trim().isEmpty ? 'Eigenes Workout' : name.trim(),
      category: category ?? suggestCategory(segments),
      description: description.trim(),
      segments: List.unmodifiable(segments),
      cues: List.unmodifiable(cues),
      source: generated ? generatorSource : customWorkoutSource,
      tss: tss,
      intensityFactor: intensity,
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'description': description,
    'category': ?category?.name,
    if (generated) 'generated': true,
    'blocks': [for (final b in blocks) b.toJson()],
  };

  factory WorkoutDraft.fromJson(Map<String, dynamic> j) {
    final blocks = [
      for (final b in j['blocks'] as List)
        DraftBlock.fromJson(b as Map<String, dynamic>),
    ];
    if (blocks.isEmpty) throw FormatException('Workout ohne Schritte: $j');
    final c = j['category'] as String?;
    return WorkoutDraft(
      id: j['id'] as String,
      name: j['name'] as String? ?? '',
      description: j['description'] as String? ?? '',
      category: c == null ? null : WorkoutCategory.parse(c),
      generated: j['generated'] == true,
      blocks: blocks,
    );
  }
}

bool _sameStep(DraftStep a, DraftStep b) =>
    a.durationSec == b.durationSec &&
    a.kind == b.kind &&
    a.powerStart == b.powerStart &&
    a.powerEnd == b.powerEnd &&
    a.cadence == b.cadence &&
    a.cues.length == b.cues.length &&
    a.cues.indexed.every((e) {
      final o = b.cues[e.$1];
      return e.$2.text == o.text &&
          e.$2.offsetSec == o.offsetSec &&
          e.$2.durationSec == o.durationSec;
    });

/// Folds repeated rounds of two to six steps, e.g. 10 × (30 s / 30 s).
/// Rounds with different texts stay separate, so no text is lost.
List<DraftBlock> foldSeries(List<DraftStep> steps) {
  final out = <DraftBlock>[];
  var i = 0;
  while (i < steps.length) {
    var bestLen = 0;
    var bestRounds = 1;
    for (var len = 2; len <= 6 && i + 2 * len <= steps.length; len++) {
      var rounds = 1;
      while (rounds < DraftLimits.maxRepeat &&
          i + (rounds + 1) * len <= steps.length &&
          Iterable<int>.generate(len).every(
            (k) => _sameStep(steps[i + k], steps[i + rounds * len + k]),
          )) {
        rounds++;
      }
      if (rounds > 1 && rounds * len > bestRounds * bestLen) {
        bestLen = len;
        bestRounds = rounds;
      }
    }
    if (bestLen == 0) {
      out.add(DraftBlock.single(steps[i]));
      i++;
    } else {
      out.add(
        DraftBlock(repeat: bestRounds, steps: steps.sublist(i, i + bestLen)),
      );
      i += bestLen * bestRounds;
    }
  }
  return out;
}

/// The category whose training stimulus dominates: the hardest one with
/// enough time above its power floor.
WorkoutCategory suggestCategory(List<WorkoutSegment> segments) {
  const needed = {
    WorkoutCategory.sprint: 30,
    WorkoutCategory.anaerobic: 120,
    WorkoutCategory.vo2max: 300,
    WorkoutCategory.threshold: 480,
    WorkoutCategory.sweetspot: 480,
    WorkoutCategory.tempo: 480,
    WorkoutCategory.endurance: 600,
  };
  for (final MapEntry(key: category, value: minSec) in needed.entries) {
    final floor = zoneFloor[category]!;
    var sec = 0;
    for (final s in segments) {
      if (s.isFree ||
          s.kind == SegmentKind.warmup ||
          s.kind == SegmentKind.cooldown) {
        continue;
      }
      if ((s.powerStart! + s.powerEnd!) / 2 >= floor - 1e-9) {
        sec += s.durationSec;
      }
    }
    if (sec >= minSec) return category;
  }
  return WorkoutCategory.recovery;
}

/// Reads a duration: "8" and "8 min" are minutes, "8:30" is min:sec,
/// "1:05:00" is h:min:sec, "45s" is seconds. Null if unreadable.
int? parseDuration(String input) {
  final s = input.trim().toLowerCase().replaceAll(',', '.');
  final sec = RegExp(r'^(\d{1,5})\s*(s|sek)$').firstMatch(s);
  if (sec != null) return int.parse(sec[1]!);
  final min = RegExp(r'^(\d{1,3}(?:\.\d+)?)\s*(m|min)?$').firstMatch(s);
  if (min != null) return (double.parse(min[1]!) * 60).round();
  final clock = RegExp(r'^(?:(\d{1,2}):)?(\d{1,3}):(\d{2})$').firstMatch(s);
  if (clock == null) return null;
  final h = int.parse(clock[1] ?? '0');
  final m = int.parse(clock[2]!);
  final r = int.parse(clock[3]!);
  if (r > 59 || (h > 0 && m > 59)) return null;
  return h * 3600 + m * 60 + r;
}
