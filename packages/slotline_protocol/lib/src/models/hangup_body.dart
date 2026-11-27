import 'dart:typed_data';
import '../constants.dart';
import '../errors.dart';

/// Hangup reason codes.
enum HangupReason {
  normal(0),
  rejected(1),
  busy(2),
  timeout(3),
  error(4);

  const HangupReason(this.code);

  final int code;

  static HangupReason fromCode(int code) {
    for (final reason in HangupReason.values) {
      if (reason.code == code) return reason;
    }
    throw InvalidReasonError(code);
  }
}

/// Body of a HANGUP instruction (exactly 1 byte).
final class HangupBody {
  const HangupBody(this.reason);

  final HangupReason reason;

  /// Encodes this HANGUP body to exactly 1 byte.
  Uint8List encode() {
    return Uint8List.fromList(<int>[reason.code]);
  }

  /// Decodes a HANGUP body from raw bytes with strict checks.
  factory HangupBody.decode(Uint8List bytes) {
    if (bytes.isEmpty) {
      throw const TruncatedDataError('HANGUP body: expected 1 byte');
    }
    if (bytes.length > hangupBodyLen) {
      throw TrailingBytesError(bytes.length - hangupBodyLen);
    }
    final reason = HangupReason.fromCode(bytes[0]);
    return HangupBody(reason);
  }
}
