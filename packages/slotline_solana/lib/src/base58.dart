import 'dart:typed_data';

/// Strict Base58 encoder and decoder using the Bitcoin/Solana alphabet.
abstract final class Base58 {
  static const String alphabet =
      '123456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz';

  static final List<int> _indexes = List<int>.filled(128, -1);

  static bool _initialized = false;

  static void _init() {
    if (_initialized) return;
    for (var i = 0; i < alphabet.length; i++) {
      _indexes[alphabet.codeUnitAt(i)] = i;
    }
    _initialized = true;
  }

  /// Encodes [bytes] to a Base58 string.
  static String encode(Uint8List bytes) {
    if (bytes.isEmpty) return '';

    var zeros = 0;
    while (zeros < bytes.length && bytes[zeros] == 0) {
      zeros++;
    }

    final encoded = <int>[];
    for (var i = zeros; i < bytes.length; i++) {
      var carry = bytes[i];
      for (var j = 0; j < encoded.length; j++) {
        carry += encoded[j] << 8;
        encoded[j] = carry % 58;
        carry ~/= 58;
      }
      while (carry > 0) {
        encoded.add(carry % 58);
        carry ~/= 58;
      }
    }

    final buffer = StringBuffer();
    for (var i = 0; i < zeros; i++) {
      buffer.write('1');
    }
    for (var i = encoded.length - 1; i >= 0; i--) {
      buffer.write(alphabet[encoded[i]]);
    }
    return buffer.toString();
  }

  /// Decodes a Base58 [string] to bytes.
  static Uint8List decode(String string) {
    _init();
    if (string.isEmpty) return Uint8List(0);

    var zeros = 0;
    while (zeros < string.length && string[zeros] == '1') {
      zeros++;
    }

    final decoded = <int>[];
    for (var i = zeros; i < string.length; i++) {
      final code = string.codeUnitAt(i);
      if (code >= 128 || _indexes[code] == -1) {
        throw FormatException('Invalid Base58 character: ${string[i]}');
      }
      var carry = _indexes[code];
      for (var j = 0; j < decoded.length; j++) {
        carry += decoded[j] * 58;
        decoded[j] = carry & 0xff;
        carry >>= 8;
      }
      while (carry > 0) {
        decoded.add(carry & 0xff);
        carry >>= 8;
      }
    }

    final result = Uint8List(zeros + decoded.length);
    for (var i = 0; i < decoded.length; i++) {
      result[zeros + i] = decoded[decoded.length - 1 - i];
    }
    return result;
  }
}
