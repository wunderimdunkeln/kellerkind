import 'dart:typed_data';

/// Decodes a Heart Rate Measurement notification (0x2A37) to beats per
/// minute, or null if the payload is too short.
int? parseHeartRate(List<int> raw) {
  if (raw.isEmpty) return null;
  final flags = raw[0];
  final isUint16 = flags & 0x01 != 0;
  if (isUint16) {
    if (raw.length < 3) return null;
    return ByteData.sublistView(Uint8List.fromList(raw))
        .getUint16(1, Endian.little);
  }
  if (raw.length < 2) return null;
  return raw[1];
}
