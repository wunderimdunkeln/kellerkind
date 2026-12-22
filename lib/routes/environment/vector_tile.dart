/// Reads Mapbox vector tiles (MVT 2.1), the format map servers use for
/// OpenStreetMap data. Only what the environment needs: layers, tags and
/// geometry.
library;

import 'dart:convert';
import 'dart:typed_data';

enum TileGeometry { unknown, point, line, polygon }

class TileFeature {
  const TileFeature(this.type, this.tags, this.parts);
  final TileGeometry type;

  /// String, num or bool.
  final Map<String, Object> tags;

  /// Lines or rings as x, y, x, y, … in fractions of the tile (0..1, a bit
  /// beyond at the edges). Rings are not closed.
  final List<Float64List> parts;

  String? text(String key) => switch (tags[key]) {
    final String s => s,
    _ => null,
  };
}

/// The features of the wanted [layers], by layer name. Throws a
/// [FormatException] for anything that is no vector tile.
Map<String, List<TileFeature>> readVectorTile(
  Uint8List bytes, {
  required Set<String> layers,
}) {
  final out = <String, List<TileFeature>>{};
  try {
    final tile = _Reader(bytes);
    while (!tile.atEnd) {
      final tag = tile.varint();
      if (tag >> 3 == 3 && tag & 7 == 2) {
        _readLayer(tile.bytes(), layers, out);
      } else {
        tile.skip(tag & 7);
      }
    }
  } on RangeError {
    throw const FormatException('Kartenkachel unvollständig');
  }
  return out;
}

void _readLayer(
  Uint8List bytes,
  Set<String> wanted,
  Map<String, List<TileFeature>> out,
) {
  String name = '';
  var extent = 4096;
  final keys = <String>[], values = <Object>[], features = <Uint8List>[];
  final r = _Reader(bytes);
  while (!r.atEnd) {
    final tag = r.varint();
    switch (tag >> 3) {
      case 1 when tag & 7 == 2:
        name = utf8.decode(r.bytes());
        if (!wanted.contains(name)) return;
      case 2 when tag & 7 == 2:
        features.add(r.bytes());
      case 3 when tag & 7 == 2:
        keys.add(utf8.decode(r.bytes()));
      case 4 when tag & 7 == 2:
        values.add(_readValue(r.bytes()));
      case 5 when tag & 7 == 0:
        extent = r.varint();
      default:
        r.skip(tag & 7);
    }
  }
  if (!wanted.contains(name) || extent <= 0) return;
  // Keys and values may come after the features, so these are read last.
  (out[name] ??= []).addAll([
    for (final f in features) _readFeature(f, keys, values, extent),
  ]);
}

Object _readValue(Uint8List bytes) {
  final r = _Reader(bytes);
  Object value = '';
  while (!r.atEnd) {
    final tag = r.varint();
    switch (tag >> 3) {
      case 1 when tag & 7 == 2:
        value = utf8.decode(r.bytes());
      case 2 when tag & 7 == 5:
        value = r.float();
      case 3 when tag & 7 == 1:
        value = r.double_();
      case 4 || 5 when tag & 7 == 0:
        value = r.varint();
      case 6 when tag & 7 == 0:
        value = _zigzag(r.varint());
      case 7 when tag & 7 == 0:
        value = r.varint() != 0;
      default:
        r.skip(tag & 7);
    }
  }
  return value;
}

TileFeature _readFeature(
  Uint8List bytes,
  List<String> keys,
  List<Object> values,
  int extent,
) {
  final r = _Reader(bytes);
  final tags = <String, Object>{};
  var type = TileGeometry.unknown;
  var parts = <Float64List>[];
  while (!r.atEnd) {
    final tag = r.varint();
    switch (tag >> 3) {
      case 2 when tag & 7 == 2:
        final t = _Reader(r.bytes());
        while (!t.atEnd) {
          final key = keys[t.varint()];
          tags[key] = values[t.varint()];
        }
      case 3 when tag & 7 == 0:
        final v = r.varint();
        if (v < TileGeometry.values.length) type = TileGeometry.values[v];
      case 4 when tag & 7 == 2:
        parts = _readGeometry(r.bytes(), extent);
      default:
        r.skip(tag & 7);
    }
  }
  return TileFeature(type, tags, parts);
}

List<Float64List> _readGeometry(Uint8List bytes, int extent) {
  final r = _Reader(bytes);
  final parts = <Float64List>[];
  var current = <double>[];
  void finish() {
    if (current.isNotEmpty) parts.add(Float64List.fromList(current));
    current = <double>[];
  }

  var x = 0, y = 0;
  while (!r.atEnd) {
    final command = r.varint();
    final id = command & 7;
    if (id == 7) continue; // ClosePath
    if (id != 1 && id != 2) throw const FormatException('Kartenkachel defekt');
    for (var i = command >> 3; i > 0; i--) {
      if (id == 1) finish();
      x += _zigzag(r.varint());
      y += _zigzag(r.varint());
      current
        ..add(x / extent)
        ..add(y / extent);
    }
  }
  finish();
  return parts;
}

int _zigzag(int v) => (v >>> 1) ^ -(v & 1);

/// Protocol buffer wire format.
class _Reader {
  _Reader(this._data) : _view = ByteData.sublistView(_data);
  final Uint8List _data;
  final ByteData _view;
  int _at = 0;

  bool get atEnd => _at >= _data.length;

  int varint() {
    var result = 0, shift = 0;
    while (true) {
      final b = _data[_at++];
      result |= (b & 0x7F) << shift;
      if (b < 0x80) return result;
      shift += 7;
      if (shift > 63) throw const FormatException('Kartenkachel defekt');
    }
  }

  Uint8List bytes() {
    final length = varint();
    final from = _at;
    _at += length;
    return Uint8List.sublistView(_data, from, _at);
  }

  double float() {
    _at += 4;
    return _view.getFloat32(_at - 4, Endian.little);
  }

  double double_() {
    _at += 8;
    return _view.getFloat64(_at - 8, Endian.little);
  }

  void skip(int wire) {
    switch (wire) {
      case 0:
        varint();
      case 1:
        _at += 8;
      case 2:
        bytes();
      case 5:
        _at += 4;
      default:
        throw const FormatException('Kartenkachel defekt');
    }
  }
}
