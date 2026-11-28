import 'dart:typed_data';
import '../constants.dart';
import '../errors.dart';
import 'answer_body.dart';
import 'hangup_body.dart';
import 'ring_body.dart';

/// Sealed hierarchy of top-level Solana instructions sent to the relay program.
///
/// Instruction wire layout: `tag[1] || call_id[8] || body...`
sealed class RelayInstruction {
  const RelayInstruction({required this.tag, required this.callId});

  final int tag;
  final Uint8List callId;

  /// Encodes this instruction to raw bytes for instruction data.
  Uint8List encode();

  /// Decodes a relay instruction from raw instruction data bytes.
  factory RelayInstruction.decode(Uint8List data) {
    if (data.length < 1 + callIdLen) {
      throw const TruncatedDataError('Relay instruction header (tag + callId)');
    }
    final tag = data[0];
    final callId = Uint8List.sublistView(data, 1, 1 + callIdLen);
    final body = Uint8List.sublistView(data, 1 + callIdLen);

    switch (tag) {
      case tagRing:
        return RingInstruction(callId: callId, body: RingBody.decode(body));
      case tagAnswer:
        return AnswerInstruction(callId: callId, body: AnswerBody.decode(body));
      case tagAudio:
        return AudioInstruction.decodeBody(callId: callId, body: body);
      case tagHangup:
        return HangupInstruction(callId: callId, body: HangupBody.decode(body));
      default:
        throw InvalidTagError(tag);
    }
  }
}

/// RING instruction (tag = 1).
final class RingInstruction extends RelayInstruction {
  RingInstruction({required super.callId, required this.body})
    : super(tag: tagRing) {
    if (callId.length != callIdLen) {
      throw InvalidLengthError(
        field: 'callId',
        expected: callIdLen,
        actual: callId.length,
      );
    }
  }

  final RingBody body;

  @override
  Uint8List encode() {
    final bodyBytes = body.encode();
    final out = Uint8List(1 + callIdLen + bodyBytes.length);
    out[0] = tagRing;
    out.setRange(1, 1 + callIdLen, callId);
    out.setRange(1 + callIdLen, out.length, bodyBytes);
    return out;
  }
}

/// ANSWER instruction (tag = 2).
final class AnswerInstruction extends RelayInstruction {
  AnswerInstruction({required super.callId, required this.body})
    : super(tag: tagAnswer) {
    if (callId.length != callIdLen) {
      throw InvalidLengthError(
        field: 'callId',
        expected: callIdLen,
        actual: callId.length,
      );
    }
  }

  final AnswerBody body;

  @override
  Uint8List encode() {
    final bodyBytes = body.encode();
    final out = Uint8List(1 + callIdLen + bodyBytes.length);
    out[0] = tagAnswer;
    out.setRange(1, 1 + callIdLen, callId);
    out.setRange(1 + callIdLen, out.length, bodyBytes);
    return out;
  }
}

/// AUDIO instruction (tag = 3).
///
/// Instruction data: `0x03 || call_id[8] || seq[4 LE] || sealed`
final class AudioInstruction extends RelayInstruction {
  AudioInstruction({
    required super.callId,
    required this.seq,
    required this.sealed,
  }) : super(tag: tagAudio) {
    if (callId.length != callIdLen) {
      throw InvalidLengthError(
        field: 'callId',
        expected: callIdLen,
        actual: callId.length,
      );
    }
    if (sealed.length < minSealedBytes || sealed.length > maxSealedBytes) {
      throw InvalidSealedLengthError(sealed.length);
    }
  }

  final int seq;
  final Uint8List sealed;

  factory AudioInstruction.decodeBody({
    required Uint8List callId,
    required Uint8List body,
  }) {
    if (body.length < 4) {
      throw const TruncatedDataError(
        'Audio instruction body: missing 4-byte seq',
      );
    }
    final byteData = ByteData.sublistView(body);
    final seq = byteData.getUint32(0, Endian.little);
    final sealed = Uint8List.sublistView(body, 4);
    if (sealed.length < minSealedBytes || sealed.length > maxSealedBytes) {
      throw InvalidSealedLengthError(sealed.length);
    }
    return AudioInstruction(callId: callId, seq: seq, sealed: sealed);
  }

  @override
  Uint8List encode() {
    final out = Uint8List(1 + callIdLen + 4 + sealed.length);
    out[0] = tagAudio;
    out.setRange(1, 1 + callIdLen, callId);
    final byteData = ByteData.sublistView(out);
    byteData.setUint32(1 + callIdLen, seq, Endian.little);
    out.setRange(1 + callIdLen + 4, out.length, sealed);
    return out;
  }
}

/// HANGUP instruction (tag = 4).
final class HangupInstruction extends RelayInstruction {
  HangupInstruction({required super.callId, required this.body})
    : super(tag: tagHangup) {
    if (callId.length != callIdLen) {
      throw InvalidLengthError(
        field: 'callId',
        expected: callIdLen,
        actual: callId.length,
      );
    }
  }

  final HangupBody body;

  @override
  Uint8List encode() {
    final bodyBytes = body.encode();
    final out = Uint8List(1 + callIdLen + bodyBytes.length);
    out[0] = tagHangup;
    out.setRange(1, 1 + callIdLen, callId);
    out.setRange(1 + callIdLen, out.length, bodyBytes);
    return out;
  }
}
