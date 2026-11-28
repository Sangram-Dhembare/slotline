/// Typed hierarchy of errors produced by cryptographic operations.
sealed class CryptoError implements Exception {
  const CryptoError(this.code, this.message);

  /// Stable machine-readable error code.
  final String code;

  /// Human-readable message containing no secrets.
  final String message;

  @override
  String toString() => 'CryptoError($code): $message';
}

/// Thrown when X25519 outputs an all-zero point (low-order input attack).
final class LowOrderKeyError extends CryptoError {
  const LowOrderKeyError()
    : super(
        'crypto.low_order_key',
        'Diffie-Hellman output is all zeros (low-order key rejected)',
      );
}

/// Thrown when an Ed25519 signature fails verification.
final class InvalidSignatureError extends CryptoError {
  const InvalidSignatureError(String context)
    : super(
        'crypto.invalid_signature',
        'Ed25519 signature verification failed for $context',
      );
}

/// Thrown when the callee key confirmation HMAC check fails during handshake.
final class KeyConfirmationFailedError extends CryptoError {
  const KeyConfirmationFailedError()
    : super(
        'crypto.key_confirmation_failed',
        'Key confirmation verification failed',
      );
}

/// Thrown when ChaCha20-Poly1305 AEAD decryption or MAC authentication fails.
final class AeadAuthenticationError extends CryptoError {
  const AeadAuthenticationError()
    : super(
        'crypto.aead_auth_failed',
        'AEAD tag verification failed or ciphertext tampered',
      );
}

/// Thrown when a contact card fails decoding or validation.
final class InvalidCardError extends CryptoError {
  const InvalidCardError(String reason)
    : super('crypto.invalid_contact_card', 'Contact card error: $reason');
}

/// Thrown when an unsupported cryptographic suite is requested.
final class UnsupportedSuiteError extends CryptoError {
  const UnsupportedSuiteError(int suite)
    : super(
        'crypto.unsupported_suite',
        'Cryptographic suite $suite is not supported',
      );
}
