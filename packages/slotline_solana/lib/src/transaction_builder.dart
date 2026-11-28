import 'dart:convert';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import 'package:slotline_protocol/slotline_protocol.dart';
import 'compact_u16.dart';

/// Builder for legacy Solana transactions containing one relay program instruction.
///
/// Follows PROTOCOL.md sections 3 and 9:
/// - Fee payer and signer: sender (account 0, writable, signer)
/// - Mention address: account 1 (read-only, non-signer)
/// - Relay program id: account 2 (read-only, non-signer)
/// - Header: `[1, 0, 2]`
abstract final class RelayTransactionBuilder {
  /// Builds the serialized Solana message bytes (ready for Ed25519 signing).
  static Uint8List buildMessage({
    required Uint8List senderPubkey,
    required Uint8List mentionPubkey,
    required Uint8List relayProgramId,
    required Uint8List recentBlockhash,
    required Uint8List instructionData,
  }) {
    if (senderPubkey.length != 32) {
      throw InvalidLengthError(
        field: 'senderPubkey',
        expected: 32,
        actual: senderPubkey.length,
      );
    }
    if (mentionPubkey.length != 32) {
      throw InvalidLengthError(
        field: 'mentionPubkey',
        expected: 32,
        actual: mentionPubkey.length,
      );
    }
    if (relayProgramId.length != 32) {
      throw InvalidLengthError(
        field: 'relayProgramId',
        expected: 32,
        actual: relayProgramId.length,
      );
    }
    if (recentBlockhash.length != 32) {
      throw InvalidLengthError(
        field: 'recentBlockhash',
        expected: 32,
        actual: recentBlockhash.length,
      );
    }

    final builder = BytesBuilder(copy: false);

    // 1. Message Header (3 bytes):
    // - num_required_signatures = 1
    // - num_readonly_signed_accounts = 0
    // - num_readonly_unsigned_accounts = 2 (mention, program)
    builder.addByte(1);
    builder.addByte(0);
    builder.addByte(2);

    // 2. Account addresses (compact-u16 count = 3, followed by 3 x 32 bytes)
    CompactU16.encodeTo(3, builder);
    builder.add(senderPubkey);
    builder.add(mentionPubkey);
    builder.add(relayProgramId);

    // 3. Recent blockhash (32 bytes)
    builder.add(recentBlockhash);

    // 4. Instructions (compact-u16 count = 1)
    CompactU16.encodeTo(1, builder);

    // Instruction:
    // - program_id_index = 2
    builder.addByte(2);

    // - accounts: compact-u16 count = 2, account indices = [0, 1]
    CompactU16.encodeTo(2, builder);
    builder.addByte(0);
    builder.addByte(1);

    // - data: compact-u16 data length + instruction data bytes
    CompactU16.encodeTo(instructionData.length, builder);
    builder.add(instructionData);

    return builder.toBytes();
  }

  /// Builds the instruction data for a RING message.
  static Uint8List buildRingInstructionData({
    required Uint8List callId,
    required RingBody ringBody,
  }) {
    final bodyBytes = ringBody.encode();
    final data = Uint8List(1 + callIdLen + bodyBytes.length);
    data[0] = tagRing;
    data.setRange(1, 1 + callIdLen, callId);
    data.setRange(1 + callIdLen, data.length, bodyBytes);
    return data;
  }

  /// Builds the instruction data for an ANSWER message.
  static Uint8List buildAnswerInstructionData({
    required Uint8List callId,
    required AnswerBody answerBody,
  }) {
    final bodyBytes = answerBody.encode();
    final data = Uint8List(1 + callIdLen + bodyBytes.length);
    data[0] = tagAnswer;
    data.setRange(1, 1 + callIdLen, callId);
    data.setRange(1 + callIdLen, data.length, bodyBytes);
    return data;
  }

  /// Builds the instruction data for an AUDIO message.
  static Uint8List buildAudioInstructionData({
    required Uint8List callId,
    required int seq,
    required Uint8List sealed,
  }) {
    final data = Uint8List(1 + callIdLen + 4 + sealed.length);
    data[0] = tagAudio;
    data.setRange(1, 1 + callIdLen, callId);
    final bd = ByteData.sublistView(data);
    bd.setUint32(1 + callIdLen, seq, Endian.little);
    data.setRange(1 + callIdLen + 4, data.length, sealed);
    return data;
  }

  /// Builds the instruction data for a HANGUP message.
  static Uint8List buildHangupInstructionData({
    required Uint8List callId,
    required int reason,
  }) {
    final data = Uint8List(1 + callIdLen + 1);
    data[0] = tagHangup;
    data.setRange(1, 1 + callIdLen, callId);
    data[1 + callIdLen] = reason;
    return data;
  }

  /// Signs [messageBytes] with [signerKeyPair] and serializes into wire transaction bytes.
  static Future<Uint8List> signAndSerialize({
    required Uint8List messageBytes,
    required SimpleKeyPair signerKeyPair,
  }) async {
    final ed25519 = Ed25519();
    final sig = await ed25519.sign(messageBytes, keyPair: signerKeyPair);

    final builder = BytesBuilder(copy: false);
    // compact-u16 signature count = 1
    CompactU16.encodeTo(1, builder);
    builder.add(sig.bytes);
    builder.add(messageBytes);
    return builder.toBytes();
  }

  /// Converts transaction bytes to Base64 string for RPC `sendTransaction`.
  static String toBase64(Uint8List transactionBytes) {
    return base64.encode(transactionBytes);
  }
}
