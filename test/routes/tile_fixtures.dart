import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:kellerkind/routes/environment/elevation_grid.dart';

/// A feature to put into a test tile; [points] are lat/lng pairs.
typedef MapFeature = ({
  String layer,
  int type,
  Map<String, Object> tags,
  List<(double, double)> points,
});

MapFeature mapLine(
  String layer,
  Map<String, Object> tags,
  List<(double, double)> points,
) => (layer: layer, type: 2, tags: tags, points: points);

MapFeature mapArea(
  String layer,
  Map<String, Object> tags,
  List<(double, double)> points,
) => (layer: layer, type: 3, tags: tags, points: points);

MapFeature mapPoint(
  String layer,
  Map<String, Object> tags,
  (double, double) point,
) => (layer: layer, type: 1, tags: tags, points: [point]);

/// Writes a Mapbox vector tile. Nothing is clipped at the tile's edges;
/// lines are only in the tile they start in.
Uint8List writeTile(TileId id, List<MapFeature> all) {
  final features = all.where((f) {
    final p = tilePosition(f.points.first.$1, f.points.first.$2, id.z);
    return f.type == 3 || (p.x.floor() == id.x && p.y.floor() == id.y);
  }).toList();
  final tile = BytesBuilder();
  for (final layer in {for (final f in features) f.layer}) {
    final keys = <String>[], values = <Object>[];
    final body = BytesBuilder()
      ..add(_varint(15 << 3))
      ..add(_varint(2))
      ..add(_field(1, utf8.encode(layer)));
    for (final f in features.where((f) => f.layer == layer)) {
      final tags = BytesBuilder();
      f.tags.forEach((k, v) {
        if (!keys.contains(k)) keys.add(k);
        if (!values.contains(v)) values.add(v);
        tags
          ..add(_varint(keys.indexOf(k)))
          ..add(_varint(values.indexOf(v)));
      });
      var points = [
        for (final (lat, lng) in f.points)
          () {
            final p = tilePosition(lat, lng, id.z);
            return (
              ((p.x - id.x) * 4096).round(),
              ((p.y - id.y) * 4096).round(),
            );
          }(),
      ];
      if (f.type == 3) {
        var area = 0;
        for (var i = 0; i < points.length; i++) {
          final (x0, y0) = points[i];
          final (x1, y1) = points[(i + 1) % points.length];
          area += x0 * y1 - x1 * y0;
        }
        if (area < 0) points = points.reversed.toList();
      }
      final geometry = BytesBuilder();
      var x = 0, y = 0;
      for (final (i, p) in points.indexed) {
        if (i == 0) geometry.add(_varint(1 | 1 << 3));
        if (i == 1) geometry.add(_varint(2 | (points.length - 1) << 3));
        geometry
          ..add(_varint(_zigzag(p.$1 - x)))
          ..add(_varint(_zigzag(p.$2 - y)));
        (x, y) = p;
      }
      if (f.type == 3) geometry.add(_varint(7 | 1 << 3));
      body.add(
        _field(2, [
          ..._field(2, tags.toBytes()),
          ..._varint(3 << 3),
          ..._varint(f.type),
          ..._field(4, geometry.toBytes()),
        ]),
      );
    }
    for (final k in keys) {
      body.add(_field(3, utf8.encode(k)));
    }
    for (final v in values) {
      body.add(
        _field(
          4,
          v is String
              ? _field(1, utf8.encode(v))
              : [..._varint(4 << 3), ..._varint(v as int)],
        ),
      );
    }
    body
      ..add(_varint(5 << 3))
      ..add(_varint(4096));
    tile.add(_field(3, body.toBytes()));
  }
  return tile.toBytes();
}

int _zigzag(int v) => v >= 0 ? v * 2 : -v * 2 - 1;

List<int> _varint(int v) {
  final out = <int>[];
  while (v > 0x7F) {
    out.add(v & 0x7F | 0x80);
    v >>= 7;
  }
  return out..add(v);
}

List<int> _field(int number, List<int> bytes) => [
  ..._varint(number << 3 | 2),
  ..._varint(bytes.length),
  ...bytes,
];

/// A terrarium tile (PNG) with [height] metres at each latitude, longitude.
Uint8List writeTerrain(
  TileId id,
  double Function(double, double) height, {
  int size = ElevationGrid.tileSize,
}) {
  final rows = BytesBuilder();
  for (var y = 0; y < size; y++) {
    rows.addByte(0);
    for (var x = 0; x < size; x++) {
      final p = tileLatLng(
        id.x + (x + 0.5) / size,
        id.y + (y + 0.5) / size,
        id.z,
      );
      final v = ((height(p.lat, p.lng) + 32768) * 256).round();
      rows.add([v >> 16 & 0xFF, v >> 8 & 0xFF, v & 0xFF]);
    }
  }
  List<int> chunk(String type, List<int> data) {
    final body = [...ascii.encode(type), ...data];
    return [..._int32(data.length), ...body, ..._int32(_crc(body))];
  }

  return Uint8List.fromList([
    ...const [137, 80, 78, 71, 13, 10, 26, 10],
    ...chunk('IHDR', [..._int32(size), ..._int32(size), 8, 2, 0, 0, 0]),
    ...chunk('IDAT', zlib.encode(rows.toBytes())),
    ...chunk('IEND', const []),
  ]);
}

List<int> _int32(int v) => [
  v >> 24 & 255,
  v >> 16 & 255,
  v >> 8 & 255,
  v & 255,
];

int _crc(List<int> bytes) {
  var c = 0xFFFFFFFF;
  for (final b in bytes) {
    c ^= b;
    for (var k = 0; k < 8; k++) {
      c = c.isOdd ? 0xEDB88320 ^ (c >> 1) : c >> 1;
    }
  }
  return c ^ 0xFFFFFFFF;
}

/// A point [north] and [east] metres from latitude 48, longitude 11, where
/// the route of `hillRoute` starts.
(double, double) spot(double east, double north) =>
    (48 + north / 111320, 11 + east / (111320 * math.cos(48 * math.pi / 180)));
