import 'dart:typed_data';
import 'package:slotline_protocol/slotline_protocol.dart';

/// Utilities for Solana compact-u16 encoding and decoding.
abstract final class CompactU16 {
  /// Encodes [value] into [builder] using compact-u16 (LEB128).
  static void encodeTo(int value, BytesBuilder builder) {
    if (value < 0 || value > 0xffff) {
      throw RangeError.range(value, 0, 0xffff, 'value');
    }
    var rem = value;
    while (rem >= 0x80) {
      builder.addByte((rem & 0x7f) | 0x80);
      rem >>= 7;
    }
    builder.addByte(rem & 0x7f);
  }

  /// Encodes [value] as a compact-u16 byte array.
  static Uint8List encode(int value) {
    final builder = BytesBuilder();
    encodeTo(value, builder);
    return builder.toBytes();
  }

  /// Decodes a compact-u16 value from [bytes] starting at [offset].
  ///
  /// Returns a record with the decoded integer value and the number of bytes consumed.
  static (int value, int bytesConsumed) decode(
    Uint8List bytes, [
    int offset = 0,
  ]) {
    var value = 0;
    var shift = 0;
    var count = 0;

    while (true) {
      if (offset + count >= bytes.length) {
        throw const TruncatedDataError('compact-u16');
      }
      final byte = bytes[offset + count];
      count++;
      value |= (byte & 0x7f) << shift;
      if ((byte & 0x80) == 0) {
        break;
      }
      shift += 7;
      if (shift > 16) {
        throw const InvalidLengthError(
          field: 'compact-u16',
          expected: 2,
          actual: 3,
        );
      }
    }

    return (value, count);
  }
}
