import 'dart:typed_data';

/// Performs a constant-time comparison of two byte sequences (SEC-04).
///
/// Prevents timing attacks on HMACs, tags, and key confirmations.
bool constantTimeEquals(Uint8List a, Uint8List b) {
  if (a.length != b.length) return false;
  var result = 0;
  for (var i = 0; i < a.length; i++) {
    result |= a[i] ^ b[i];
  }
  return result == 0;
}

/// Best-effort zeroization of a byte buffer in memory (SEC-17).
void zeroize(Uint8List buffer) {
  buffer.fillRange(0, buffer.length, 0);
}
