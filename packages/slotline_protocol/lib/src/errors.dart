/// Typed hierarchy of errors produced by protocol decoders and parsers.
sealed class ProtocolError implements Exception {
  const ProtocolError(this.code, this.message);

  /// Stable machine-readable error code.
  final String code;

  /// Human-readable description containing no secrets.
  final String message;

  @override
  String toString() => 'ProtocolError($code): $message';
}

/// Thrown when data length does not match the exact expected length.
final class InvalidLengthError extends ProtocolError {
  const InvalidLengthError({
    required String field,
    required int expected,
    required int actual,
  }) : super(
         'protocol.invalid_length',
         '$field length mismatch: expected $expected bytes, got $actual bytes',
       );
}

/// Thrown when an unknown or unsupported protocol version is encountered.
final class InvalidVersionError extends ProtocolError {
  const InvalidVersionError(int version)
    : super(
        'protocol.invalid_version',
        'Unsupported protocol version: $version',
      );
}

/// Thrown when an unknown instruction tag is encountered.
final class InvalidTagError extends ProtocolError {
  const InvalidTagError(int tag)
    : super('protocol.invalid_tag', 'Unknown instruction tag: $tag');
}

/// Thrown when an unknown cryptographic suite is encountered.
final class InvalidSuiteError extends ProtocolError {
  const InvalidSuiteError(int suite)
    : super(
        'protocol.invalid_suite',
        'Unsupported cryptographic suite: $suite',
      );
}

/// Thrown when reserved bits in flags are non-zero.
final class InvalidReservedBitsError extends ProtocolError {
  const InvalidReservedBitsError(int flags)
    : super(
        'protocol.invalid_reserved_bits',
        'Reserved bits must be zero, got flags: $flags',
      );
}

/// Thrown when audio batch frame count is out of bounds (1 to 20).
final class InvalidFrameCountError extends ProtocolError {
  const InvalidFrameCountError(int count)
    : super(
        'protocol.invalid_frame_count',
        'Frame count must be between 1 and 20, got $count',
      );
}

/// Thrown when an individual audio frame has invalid length (e.g. 0).
final class InvalidFrameLengthError extends ProtocolError {
  const InvalidFrameLengthError(int length)
    : super(
        'protocol.invalid_frame_length',
        'Frame length must be greater than 0, got $length',
      );
}

/// Thrown when a hangup reason code is outside 0..4.
final class InvalidReasonError extends ProtocolError {
  const InvalidReasonError(int reason)
    : super('protocol.invalid_reason', 'Invalid hangup reason code: $reason');
}

/// Thrown when base64 decoding fails due to invalid characters or non-canonical padding.
final class InvalidBase64Error extends ProtocolError {
  const InvalidBase64Error(String reason)
    : super('protocol.invalid_base64', 'Base64 decoding failed: $reason');
}

/// Thrown when the slice count in a relay log line is unexpected for the tag.
final class InvalidSliceCountError extends ProtocolError {
  const InvalidSliceCountError({required int expected, required int actual})
    : super(
        'protocol.invalid_slice_count',
        'Expected $expected log slices, got $actual',
      );
}

/// Thrown when input data ends prematurely.
final class TruncatedDataError extends ProtocolError {
  const TruncatedDataError(String context)
    : super(
        'protocol.truncated_data',
        'Unexpected end of input while reading $context',
      );
}

/// Thrown when unexpected trailing bytes remain after parsing a complete message.
final class TrailingBytesError extends ProtocolError {
  const TrailingBytesError(int count)
    : super(
        'protocol.trailing_bytes',
        'Unexpected $count trailing bytes after message body',
      );
}

/// Thrown when sealed audio payload length is out of protocol limits (17..1000).
final class InvalidSealedLengthError extends ProtocolError {
  const InvalidSealedLengthError(int length)
    : super(
        'protocol.invalid_sealed_length',
        'Sealed audio length must be between 17 and 1000 bytes, got $length',
      );
}
