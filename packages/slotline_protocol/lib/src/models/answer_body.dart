import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import '../constants.dart';
import '../errors.dart';

/// Body of an ANSWER instruction (exactly 161 bytes).
final class AnswerBody {
  AnswerBody({
    this.version = protoVersion,
    required this.calleeWallet,
    required this.ephX25519,
    required this.keyConfirm,
    required this.bindingSig,
  }) {
    if (version != protoVersion) {
      throw InvalidVersionError(version);
    }
    if (calleeWallet.length != 32) {
      throw InvalidLengthError(
        field: 'calleeWallet',
        expected: 32,
        actual: calleeWallet.length,
      );
    }
    if (ephX25519.length != 32) {
      throw InvalidLengthError(
        field: 'ephX25519',
        expected: 32,
        actual: ephX25519.length,
      );
    }
    if (keyConfirm.length != 32) {
      throw InvalidLengthError(
        field: 'keyConfirm',
        expected: 32,
        actual: keyConfirm.length,
      );
    }
    if (bindingSig.length != 64) {
      throw InvalidLengthError(
        field: 'bindingSig',
        expected: 64,
        actual: bindingSig.length,
      );
    }
  }

  final int version;
  final Uint8List calleeWallet;
  final Uint8List ephX25519;
  final Uint8List keyConfirm;
  final Uint8List bindingSig;

  /// Encodes this ANSWER body to exactly 161 bytes.
  Uint8List encode() {
    final out = Uint8List(answerBodyLen);
    var offset = 0;
    out[offset++] = version;
    out.setRange(offset, offset + 32, calleeWallet);
    offset += 32;
    out.setRange(offset, offset + 32, ephX25519);
    offset += 32;
    out.setRange(offset, offset + 32, keyConfirm);
    offset += 32;
    out.setRange(offset, offset + 64, bindingSig);
    return out;
  }

  /// Decodes an ANSWER body from raw bytes with exact 161-byte strict length check.
  factory AnswerBody.decode(Uint8List bytes) {
    if (bytes.length < answerBodyLen) {
      throw TruncatedDataError(
        'ANSWER body: expected $answerBodyLen bytes, got ${bytes.length}',
      );
    }
    if (bytes.length > answerBodyLen) {
      throw TrailingBytesError(bytes.length - answerBodyLen);
    }
    final version = bytes[0];
    if (version != protoVersion) {
      throw InvalidVersionError(version);
    }
    var offset = 1;
    final calleeWallet = Uint8List.sublistView(bytes, offset, offset + 32);
    offset += 32;
    final ephX25519 = Uint8List.sublistView(bytes, offset, offset + 32);
    offset += 32;
    final keyConfirm = Uint8List.sublistView(bytes, offset, offset + 32);
    offset += 32;
    final bindingSig = Uint8List.sublistView(bytes, offset, offset + 64);

    return AnswerBody(
      version: version,
      calleeWallet: calleeWallet,
      ephX25519: ephX25519,
      keyConfirm: keyConfirm,
      bindingSig: bindingSig,
    );
  }

  /// Computes the 32-byte digest that `bindingSig` must sign/verify.
  ///
  /// Formula: `H("slotline/answer/v1" || call_id || signer || eph_x25519 || key_confirm || H(ring_body))`
  Uint8List computeBindingDigest({
    required Uint8List callId,
    required Uint8List signer,
    required Uint8List ringBodyBytes,
  }) {
    if (callId.length != callIdLen) {
      throw InvalidLengthError(
        field: 'callId',
        expected: callIdLen,
        actual: callId.length,
      );
    }
    if (signer.length != 32) {
      throw InvalidLengthError(
        field: 'signer',
        expected: 32,
        actual: signer.length,
      );
    }
    final ringHash = sha256.convert(ringBodyBytes).bytes;

    final buffer = Uint8List(
      DomainLabels.answerBytes.length + callIdLen + 32 + 32 + 32 + 32,
    );
    var offset = 0;
    buffer.setRange(
      offset,
      offset + DomainLabels.answerBytes.length,
      DomainLabels.answerBytes,
    );
    offset += DomainLabels.answerBytes.length;
    buffer.setRange(offset, offset + callIdLen, callId);
    offset += callIdLen;
    buffer.setRange(offset, offset + 32, signer);
    offset += 32;
    buffer.setRange(offset, offset + 32, ephX25519);
    offset += 32;
    buffer.setRange(offset, offset + 32, keyConfirm);
    offset += 32;
    buffer.setRange(offset, offset + 32, ringHash);

    return Uint8List.fromList(sha256.convert(buffer).bytes);
  }
}
