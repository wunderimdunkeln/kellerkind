/// Datenmodell für Workouts (Format-Version 1, siehe assets/workouts/README.md).
///
/// Leistung ist immer ein Anteil der FTP (1.0 = 100 %). Ein Segment mit
/// gleicher Start- und Endleistung ist konstant, sonst eine lineare Rampe.
/// Segmente ohne Leistung sind freie Fahrt (Trainer nicht im ERG-Modus).
library;

enum WorkoutCategory {
  recovery('Regeneration'),
  endurance('Grundlage'),
  tempo('Tempo'),
  sweetspot('Sweet Spot'),
  threshold('Schwelle'),
  overunder('Over-Under'),
  vo2max('VO2max'),
  anaerobic('Anaerob'),
  sprint('Sprint'),
  test('FTP-Test');

  const WorkoutCategory(this.label);

  /// Deutsche Bezeichnung für die Oberfläche.
  final String label;

  static WorkoutCategory parse(String s) => WorkoutCategory.values.firstWhere(
        (c) => c.name == s,
        orElse: () => throw FormatException('Unbekannte Kategorie: $s'),
      );
}

enum SegmentKind { warmup, work, recovery, cooldown, free }

class WorkoutSegment {
  const WorkoutSegment({
    required this.durationSec,
    required this.powerStart,
    required this.powerEnd,
    required this.kind,
    this.cadence,
  });

  final int durationSec;

  /// Anteil der FTP am Anfang, null bei freier Fahrt.
  final double? powerStart;

  /// Anteil der FTP am Ende, null bei freier Fahrt.
  final double? powerEnd;
  final SegmentKind kind;

  /// Empfohlene Trittfrequenz in U/min, optional.
  final int? cadence;

  bool get isFree => powerStart == null;
  bool get isRamp => !isFree && powerStart != powerEnd;

  /// Zielleistung (Anteil FTP) nach [offsetSec] Sekunden im Segment.
  double? powerAt(double offsetSec) {
    if (isFree) return null;
    final f = (offsetSec / durationSec).clamp(0.0, 1.0);
    return powerStart! + (powerEnd! - powerStart!) * f;
  }

  factory WorkoutSegment.fromJson(Map<String, dynamic> j) {
    final d = (j['durationSec'] as num).toInt();
    if (d <= 0) throw FormatException('Segmentdauer muss > 0 sein: $d');
    final a = (j['powerStart'] as num?)?.toDouble();
    final b = (j['powerEnd'] as num?)?.toDouble() ?? a;
    return WorkoutSegment(
      durationSec: d,
      powerStart: a,
      powerEnd: b,
      kind: SegmentKind.values.byName(j['kind'] as String? ?? 'work'),
      cadence: (j['cadence'] as num?)?.toInt(),
    );
  }
}

class WorkoutCue {
  const WorkoutCue({required this.atSec, required this.text, this.durationSec = 10});

  /// Sekunde ab Workout-Beginn, zu der der Hinweis erscheint.
  final int atSec;
  final String text;

  /// Wie lange der Hinweis sichtbar bleibt.
  final int durationSec;

  factory WorkoutCue.fromJson(Map<String, dynamic> j) => WorkoutCue(
        atSec: (j['atSec'] as num).toInt(),
        text: j['text'] as String,
        durationSec: (j['durationSec'] as num?)?.toInt() ?? 10,
      );
}

class WorkoutSource {
  const WorkoutSource({
    required this.name,
    required this.url,
    required this.license,
    required this.attribution,
  });

  final String name;
  final String url;
  final String license;
  final String attribution;

  factory WorkoutSource.fromJson(Map<String, dynamic> j) => WorkoutSource(
        name: j['name'] as String,
        url: j['url'] as String? ?? '',
        license: j['license'] as String? ?? '',
        attribution: j['attribution'] as String? ?? '',
      );
}

class Workout {
  Workout({
    required this.id,
    required this.name,
    required this.category,
    required this.description,
    required this.segments,
    required this.cues,
    required this.source,
    this.tss,
    this.intensityFactor,
  }) : durationSec = segments.fold(0, (s, x) => s + x.durationSec);

  final String id;
  final String name;
  final WorkoutCategory category;
  final String description;
  final List<WorkoutSegment> segments;
  final List<WorkoutCue> cues;
  final WorkoutSource source;
  final int durationSec;
  final int? tss;
  final double? intensityFactor;

  /// Segment und Versatz darin zur Workout-Sekunde [t]; null nach dem Ende.
  ({int index, double offsetSec})? segmentAt(double t) {
    if (t < 0) return null;
    var start = 0;
    for (var i = 0; i < segments.length; i++) {
      final end = start + segments[i].durationSec;
      if (t < end) return (index: i, offsetSec: t - start);
      start = end;
    }
    return null;
  }

  /// Zielleistung (Anteil FTP) zur Workout-Sekunde [t]. Null bei freier
  /// Fahrt oder nach dem Ende.
  double? targetAt(double t) {
    final s = segmentAt(t);
    return s == null ? null : segments[s.index].powerAt(s.offsetSec);
  }

  /// Zielleistung in Watt für eine konkrete FTP.
  int? targetWattsAt(double t, int ftp) {
    final p = targetAt(t);
    return p == null ? null : (p * ftp).round();
  }

  /// Der Hinweis, der zur Sekunde [t] sichtbar ist, falls einer.
  WorkoutCue? cueAt(double t) {
    WorkoutCue? hit;
    for (final c in cues) {
      if (c.atSec > t) break;
      if (t < c.atSec + c.durationSec) hit = c;
    }
    return hit;
  }

  factory Workout.fromJson(Map<String, dynamic> j, WorkoutSource source) {
    final segs = (j['segments'] as List)
        .map((e) => WorkoutSegment.fromJson(e as Map<String, dynamic>))
        .toList(growable: false);
    if (segs.isEmpty) throw FormatException('Workout ohne Segmente: ${j['id']}');
    final cues = ((j['cues'] as List?) ?? const [])
        .map((e) => WorkoutCue.fromJson(e as Map<String, dynamic>))
        .toList()
      ..sort((a, b) => a.atSec.compareTo(b.atSec));
    return Workout(
      id: j['id'] as String,
      name: j['name'] as String,
      category: WorkoutCategory.parse(j['category'] as String),
      description: j['description'] as String? ?? '',
      segments: segs,
      cues: List.unmodifiable(cues),
      source: source,
      tss: (j['tss'] as num?)?.toInt(),
      intensityFactor: (j['intensityFactor'] as num?)?.toDouble(),
    );
  }
}

/// Liest eine Bibliotheksdatei (eine Quelle, viele Workouts).
List<Workout> parseWorkoutFile(Map<String, dynamic> doc) {
  final version = doc['formatVersion'];
  if (version != 1) {
    throw FormatException('Nicht unterstützte Format-Version: $version');
  }
  final source = WorkoutSource.fromJson(doc['source'] as Map<String, dynamic>);
  return (doc['workouts'] as List)
      .map((e) => Workout.fromJson(e as Map<String, dynamic>, source))
      .toList(growable: false);
}
