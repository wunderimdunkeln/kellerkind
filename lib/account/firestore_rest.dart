import 'dart:convert';

import 'package:http/http.dart' as http;

import 'firebase_config.dart';

/// Firestore request failed (status code and server message).
class FirestoreException implements Exception {
  const FirestoreException(this.status, this.message);
  final int status;
  final String message;
  @override
  String toString() => 'FirestoreException($status): $message';
}

/// Reads and replaces single Firestore documents over the REST API.
class FirestoreRest {
  FirestoreRest({
    this.config = FirebaseConfig.mybrevet,
    http.Client? httpClient,
  }) : _http = httpClient ?? http.Client();

  final FirebaseConfig config;
  final http.Client _http;

  Uri _doc(String path) => Uri.parse(
    'https://firestore.googleapis.com/v1/projects/${config.projectId}'
    '/databases/(default)/documents/$path',
  );

  /// The document as plain Dart values, or null if it does not exist.
  Future<Map<String, dynamic>?> get(String path, String idToken) async {
    final res = await _http.get(
      _doc(path),
      headers: {'Authorization': 'Bearer $idToken'},
    );
    if (res.statusCode == 404) return null;
    final j = _check(res);
    return decodeFields(j['fields'] as Map<String, dynamic>? ?? const {});
  }

  /// Replaces the whole document with [data].
  Future<void> set(
    String path,
    String idToken,
    Map<String, Object?> data,
  ) async {
    final res = await _http.patch(
      _doc(path),
      headers: {
        'Authorization': 'Bearer $idToken',
        'Content-Type': 'application/json',
      },
      body: jsonEncode({'fields': encodeFields(data)}),
    );
    _check(res);
  }

  Map<String, dynamic> _check(http.Response res) {
    Map<String, dynamic>? j;
    try {
      j = jsonDecode(res.body) as Map<String, dynamic>;
    } on Object {
      j = null;
    }
    if (res.statusCode == 200 && j != null) return j;
    final err = j?['error'];
    throw FirestoreException(
      res.statusCode,
      err is Map ? '${err['message']}' : res.body,
    );
  }
}

/// Marks a value to be stored as a Firestore timestamp.
class FirestoreTimestamp {
  const FirestoreTimestamp(this.time);
  final DateTime time;
}

Map<String, dynamic> encodeFields(Map<String, Object?> data) => {
  for (final e in data.entries) e.key: encodeValue(e.value),
};

Map<String, dynamic> encodeValue(Object? v) => switch (v) {
  null => {'nullValue': null},
  bool b => {'booleanValue': b},
  int i => {'integerValue': '$i'},
  double d => {'doubleValue': d},
  String s => {'stringValue': s},
  DateTime t => {'timestampValue': t.toUtc().toIso8601String()},
  FirestoreTimestamp t => {'timestampValue': t.time.toUtc().toIso8601String()},
  List<Object?> l => {
    'arrayValue': {'values': l.map(encodeValue).toList()},
  },
  Map<String, Object?> m => {
    'mapValue': {'fields': encodeFields(m)},
  },
  _ => throw ArgumentError('Firestore cannot store ${v.runtimeType}'),
};

Map<String, dynamic> decodeFields(Map<String, dynamic> fields) => {
  for (final e in fields.entries)
    e.key: decodeValue(e.value as Map<String, dynamic>),
};

/// Timestamps come back as ISO strings.
Object? decodeValue(Map<String, dynamic> v) {
  if (v.containsKey('nullValue')) return null;
  if (v['booleanValue'] case final bool b) return b;
  if (v['integerValue'] case final Object i) return int.parse('$i');
  if (v['doubleValue'] case final num d) return d.toDouble();
  if (v['stringValue'] case final String s) return s;
  if (v['timestampValue'] case final String t) return t;
  if (v['arrayValue'] case final Map<String, dynamic> a) {
    return ((a['values'] as List?) ?? const [])
        .map((e) => decodeValue(e as Map<String, dynamic>))
        .toList();
  }
  if (v['mapValue'] case final Map<String, dynamic> m) {
    return decodeFields(m['fields'] as Map<String, dynamic>? ?? const {});
  }
  return null; // bytes, references, geo points: not used here
}
