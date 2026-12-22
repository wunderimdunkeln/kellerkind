import 'dart:convert';
import 'dart:io';

import '../coach/history.dart';

/// What Kellerkind keeps per rider: FTP and training history. Stored in a
/// local file and, when signed in, in the shared account
/// (`users/{uid}/prefs/kellerkind`).
class RiderProfile {
  const RiderProfile({
    required this.ftp,
    required this.history,
    required this.updatedAt,
  });

  final int ftp;
  final TrainingHistory history;
  final DateTime updatedAt;

  static RiderProfile initial() => RiderProfile(
    ftp: 200,
    history: TrainingHistory(const []),
    updatedAt: DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
  );

  /// The `profile` map of the cloud document (rules: at most 20 fields).
  Map<String, Object?> profileFields() => {'ftp': ftp};

  Map<String, Object?> historyFields() => {
    'rides': [for (final r in history.rides) r.toJson()],
  };

  Map<String, Object?> toJson() => {
    'profile': profileFields(),
    'history': historyFields(),
    'updatedAt': updatedAt.toUtc().toIso8601String(),
  };

  /// Reads both the local file and the cloud document (same shape).
  factory RiderProfile.fromJson(Map<String, dynamic> j) {
    final p = j['profile'] as Map<String, dynamic>? ?? const {};
    final h = j['history'] as Map<String, dynamic>? ?? const {};
    final ftp = (p['ftp'] as num?)?.toInt();
    return RiderProfile(
      ftp: ftp != null && ftp >= 50 && ftp <= 600 ? ftp : 200,
      history: TrainingHistory.fromJson(h),
      updatedAt:
          DateTime.tryParse('${j['updatedAt']}') ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    );
  }
}

/// Merges two histories: every ride once, identified by start time and
/// workout. Keeps the newest 1500 rides (limit of the Firestore rules).
TrainingHistory mergeHistories(TrainingHistory a, TrainingHistory b) {
  final byKey = <String, CompletedRide>{};
  // Eine Kopie ohne Rückmeldung (RPE/Bewertung/Gefühl) überschreibt keine mit.
  int info(CompletedRide r) =>
      (r.rpe != null ? 4 : 0) +
      (r.liked != null ? 2 : 0) +
      (r.feeling != null ? 1 : 0);
  for (final r in [...a.rides, ...b.rides]) {
    final key = '${r.date.toUtc().toIso8601String()}|${r.workoutId}';
    final prev = byKey[key];
    if (prev != null && info(prev) > info(r)) continue;
    byKey[key] = r;
  }
  final all = byKey.values.toList()..sort((x, y) => x.date.compareTo(y.date));
  const max = 1500;
  return TrainingHistory(
    all.length > max ? all.sublist(all.length - max) : all,
  );
}

/// Keeps the profile as JSON in a file in the app-support folder.
class RiderProfileFile {
  RiderProfileFile(this.file);
  final File file;

  Future<RiderProfile?> load() async {
    if (!await file.exists()) return null;
    try {
      return RiderProfile.fromJson(
        jsonDecode(await file.readAsString()) as Map<String, dynamic>,
      );
    } on Object {
      return null; // corrupt file: start fresh
    }
  }

  Future<void> save(RiderProfile p) async {
    await file.parent.create(recursive: true);
    await file.writeAsString(jsonEncode(p.toJson()), flush: true);
  }
}
