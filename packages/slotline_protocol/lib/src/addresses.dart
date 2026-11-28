import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'constants.dart';
import 'errors.dart';

/// Direction of stream traffic between caller and callee.
enum StreamDirection {
  /// Audio and signaling from caller (Alice) to callee (Bob).
  callerToCallee(0),

  /// Audio and signaling from callee (Bob) to caller (Alice).
  calleeToCaller(1);

  const StreamDirection(this.byteValue);

  /// 1-byte value used in routing address derivation.
  final int byteValue;
}

/// Derives the 32-byte inbox routing address for a user wallet pubkey.
///
/// Formula: `H("slotline/inbox/v1" || userPubkey)`
Uint8List deriveInboxAddress(Uint8List userPubkey) {
  if (userPubkey.length != 32) {
    throw InvalidLengthError(
      field: 'userPubkey',
      expected: 32,
      actual: userPubkey.length,
    );
  }
  final buffer = Uint8List(DomainLabels.inboxBytes.length + 32);
  buffer.setRange(0, DomainLabels.inboxBytes.length, DomainLabels.inboxBytes);
  buffer.setRange(DomainLabels.inboxBytes.length, buffer.length, userPubkey);

  final digest = sha256.convert(buffer);
  return Uint8List.fromList(digest.bytes);
}

/// Derives the 32-byte directional stream routing address for a call.
///
/// Formula: `H("slotline/stream/v1" || callId || dirByte)`
Uint8List deriveStreamAddress({
  required Uint8List callId,
  required StreamDirection direction,
}) {
  if (callId.length != callIdLen) {
    throw InvalidLengthError(
      field: 'callId',
      expected: callIdLen,
      actual: callId.length,
    );
  }
  final buffer = Uint8List(DomainLabels.streamBytes.length + callIdLen + 1);
  var offset = 0;
  buffer.setRange(
    offset,
    offset + DomainLabels.streamBytes.length,
    DomainLabels.streamBytes,
  );
  offset += DomainLabels.streamBytes.length;
  buffer.setRange(offset, offset + callIdLen, callId);
  offset += callIdLen;
  buffer[offset] = direction.byteValue;

  final digest = sha256.convert(buffer);
  return Uint8List.fromList(digest.bytes);
}

/// Derives the 32-byte routing address for a broadcast radio channel.
///
/// Formula: `H("slotline/broadcast/v1" || channelId)`
Uint8List deriveBroadcastAddress(Uint8List channelId) {
  if (channelId.length != callIdLen) {
    throw InvalidLengthError(
      field: 'channelId',
      expected: callIdLen,
      actual: channelId.length,
    );
  }
  final buffer = Uint8List(DomainLabels.broadcastBytes.length + callIdLen);
  buffer.setRange(0, DomainLabels.broadcastBytes.length, DomainLabels.broadcastBytes);
  buffer.setRange(DomainLabels.broadcastBytes.length, buffer.length, channelId);

  final digest = sha256.convert(buffer);
  return Uint8List.fromList(digest.bytes);
}
