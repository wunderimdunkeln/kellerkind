import 'dart:math' as math;
import 'dart:typed_data';

/// Number of a map tile (Web Mercator, like all common map servers).
typedef TileId = ({int z, int x, int y});

/// Position in tiles at zoom level [z]; whole numbers are tile corners.
({double x, double y}) tilePosition(double lat, double lng, int z) {
  final n = 1 << z;
  final phi = lat * math.pi / 180;
  final y = (1 - math.log(math.tan(phi) + 1 / math.cos(phi)) / math.pi) / 2 * n;
  return (x: (lng + 180) / 360 * n, y: y.clamp(0, n - 1e-9));
}

/// Latitude and longitude of a position in tiles.
({double lat, double lng}) tileLatLng(double x, double y, int z) {
  final n = 1 << z;
  final t = math.pi * (1 - 2 * y / n);
  final sinh = (math.exp(t) - math.exp(-t)) / 2;
  return (lat: math.atan(sinh) * 180 / math.pi, lng: x / n * 360 - 180);
}

/// Elevation of the terrain in an area, put together from square tiles.
class ElevationGrid {
  ElevationGrid(this.zoom, this.tiles);

  static const tileSize = 256;

  final int zoom;

  /// Metres, [tileSize] squared values per tile, row by row from north.
  /// Tiles that do not exist (open sea) are missing and count as 0 m.
  final Map<TileId, Float32List> tiles;

  double at(double lat, double lng) {
    final p = tilePosition(lat, lng, zoom);
    // Values stand for the middle of a pixel.
    final x = p.x * tileSize - 0.5, y = p.y * tileSize - 0.5;
    final x0 = x.floor(), y0 = y.floor();
    final fx = x - x0, fy = y - y0;
    final top = _pixel(x0, y0) * (1 - fx) + _pixel(x0 + 1, y0) * fx;
    final bottom = _pixel(x0, y0 + 1) * (1 - fx) + _pixel(x0 + 1, y0 + 1) * fx;
    return top * (1 - fy) + bottom * fy;
  }

  double _pixel(int x, int y) {
    final n = 1 << zoom;
    final row = y.clamp(0, n * tileSize - 1);
    final id = (z: zoom, x: (x / tileSize).floor() % n, y: row ~/ tileSize);
    final t = tiles[id];
    return t == null ? 0 : t[row % tileSize * tileSize + x % tileSize];
  }
}

/// Elevations from the pixels (RGBA) of a "terrarium" tile.
Float32List terrariumElevations(Uint8List rgba) {
  final out = Float32List(rgba.length ~/ 4);
  for (var i = 0; i < out.length; i++) {
    out[i] =
        rgba[i * 4] * 256 + rgba[i * 4 + 1] + rgba[i * 4 + 2] / 256 - 32768;
  }
  return out;
}
