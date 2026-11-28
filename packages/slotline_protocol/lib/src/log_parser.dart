import 'dart:convert';
import 'dart:typed_data';
import 'constants.dart';
import 'errors.dart';
import 'models/answer_body.dart';
import 'models/hangup_body.dart';
import 'models/ring_body.dart';

/// Parsed message emitted by the on-chain relay program.
sealed class ParsedRelayMessage {
  const ParsedRelayMessage({
    required this.tag,
    required this.signer,
    required this.callId,
  });

  final int tag;
  final Uint8List signer;
  final Uint8List callId;
}

/// Parsed RING message from relay log.
final class ParsedRingMessage extends ParsedRelayMessage {
  const ParsedRingMessage({
    required super.signer,
    required super.callId,
    required this.body,
  }) : super(tag: tagRing);

  final RingBody body;
}

/// Parsed ANSWER message from relay log.
final class ParsedAnswerMessage extends ParsedRelayMessage {
  const ParsedAnswerMessage({
    required super.signer,
    required super.callId,
    required this.body,
  }) : super(tag: tagAnswer);

  final AnswerBody body;
}

/// Parsed AUDIO message from relay log.
final class ParsedAudioMessage extends ParsedRelayMessage {
  const ParsedAudioMessage({
    required super.signer,
    required super.callId,
    required this.seq,
    required this.sealed,
  }) : super(tag: tagAudio);

  final int seq;
  final Uint8List sealed;
}

/// Parsed HANGUP message from relay log.
final class ParsedHangupMessage extends ParsedRelayMessage {
  const ParsedHangupMessage({
    required super.signer,
    required super.callId,
    required this.body,
  }) : super(tag: tagHangup);

  final HangupBody body;
}

/// Strict base64 decoder enforcing canonical padding and alphabet.
Uint8List strictBase64Decode(String input) {
  if (input.isEmpty) return Uint8List(0);
  if (input.length % 4 != 0) {
    throw InvalidBase64Error(
      'Length must be a multiple of 4, got length ${input.length}',
    );
  }
  // Check for invalid characters
  final validChars = RegExp(r'^[A-Za-z0-9+/]+={0,2}$');
  if (!validChars.hasMatch(input)) {
    throw InvalidBase64Error(
      'Contains non-base64 or improperly placed padding characters: "$input"',
    );
  }
  try {
    return base64.decode(input);
  } on FormatException catch (e) {
    throw InvalidBase64Error(e.message);
  }
}

/// Parses a relay `Program data: ...` log line into a typed message.
///
/// Returns `null` if the line does not start with `Program data: `.
/// Throws a typed [ProtocolError] if the format, slices, or fields are invalid.
ParsedRelayMessage? parseRelayLogLine(String logLine) {
  const prefix = 'Program data: ';
  if (!logLine.startsWith(prefix)) return null;

  final rawSlices = logLine.substring(prefix.length).trim().split(' ');
  if (rawSlices.isEmpty || rawSlices[0].isEmpty) {
    throw const TruncatedDataError('Empty Program data slices');
  }

  final decodedSlices = <Uint8List>[];
  for (final s in rawSlices) {
    decodedSlices.add(strictBase64Decode(s));
  }

  // Minimum slices for any tag is 4: tag, signer, call_id, body
  if (decodedSlices.length < 4) {
    throw InvalidSliceCountError(expected: 4, actual: decodedSlices.length);
  }

  final tagSlice = decodedSlices[0];
  if (tagSlice.length != 1) {
    throw InvalidLengthError(
      field: 'tag',
      expected: 1,
      actual: tagSlice.length,
    );
  }
  final tag = tagSlice[0];

  final signer = decodedSlices[1];
  if (signer.length != 32) {
    throw InvalidLengthError(
      field: 'signer',
      expected: 32,
      actual: signer.length,
    );
  }

  final callId = decodedSlices[2];
  if (callId.length != callIdLen) {
    throw InvalidLengthError(
      field: 'callId',
      expected: callIdLen,
      actual: callId.length,
    );
  }

  switch (tag) {
    case tagRing:
      if (decodedSlices.length != 4) {
        throw InvalidSliceCountError(expected: 4, actual: decodedSlices.length);
      }
      final body = RingBody.decode(decodedSlices[3]);
      return ParsedRingMessage(signer: signer, callId: callId, body: body);

    case tagAnswer:
      if (decodedSlices.length != 4) {
        throw InvalidSliceCountError(expected: 4, actual: decodedSlices.length);
      }
      final body = AnswerBody.decode(decodedSlices[3]);
      return ParsedAnswerMessage(signer: signer, callId: callId, body: body);

    case tagAudio:
      if (decodedSlices.length != 5) {
        throw InvalidSliceCountError(expected: 5, actual: decodedSlices.length);
      }
      final seqSlice = decodedSlices[3];
      if (seqSlice.length != 4) {
        throw InvalidLengthError(
          field: 'seq',
          expected: 4,
          actual: seqSlice.length,
        );
      }
      final seq = ByteData.sublistView(seqSlice).getUint32(0, Endian.little);
      final sealed = decodedSlices[4];
      if (sealed.length < minSealedBytes || sealed.length > maxSealedBytes) {
        throw InvalidSealedLengthError(sealed.length);
      }
      return ParsedAudioMessage(
        signer: signer,
        callId: callId,
        seq: seq,
        sealed: sealed,
      );

    case tagHangup:
      if (decodedSlices.length != 4) {
        throw InvalidSliceCountError(expected: 4, actual: decodedSlices.length);
      }
      final body = HangupBody.decode(decodedSlices[3]);
      return ParsedHangupMessage(signer: signer, callId: callId, body: body);

    default:
      throw InvalidTagError(tag);
  }
}
