import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import '../constants.dart';
import '../errors.dart';

/// Body of a RING instruction.
final class RingBody {
  RingBody({
    this.version = protoVersion,
    required this.suite,
    required this.callerWallet,
    required this.ephX25519,
    required this.kemCt,
    required this.bindingSig,
  }) {
    if (version != protoVersion) {
      throw InvalidVersionError(version);
    }
    if (suite < suiteX25519 || suite > suiteX25519MlKem768) {
      throw InvalidSuiteError(suite);
    }
    if (callerWallet.length != 32) {
      throw InvalidLengthError(
        field: 'callerWallet',
        expected: 32,
        actual: callerWallet.length,
      );
    }
    if (ephX25519.length != 32) {
      throw InvalidLengthError(
        field: 'ephX25519',
        expected: 32,
        actual: ephX25519.length,
      );
    }
    final expectedKemCtLen = _expectedKemCtLength(suite);
    if (kemCt.length != expectedKemCtLen) {
      throw InvalidLengthError(
        field: 'kemCt',
        expected: expectedKemCtLen,
        actual: kemCt.length,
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
  final int suite;
  final Uint8List callerWallet;
  final Uint8List ephX25519;
  final Uint8List kemCt;
  final Uint8List bindingSig;

  static int _expectedKemCtLength(int suite) {
    switch (suite) {
      case suiteX25519:
        return kemCtLenSuite1;
      case suiteX25519MlKem512:
        return kemCtLenSuite2;
      case suiteX25519MlKem768:
        return kemCtLenSuite3;
      default:
        throw InvalidSuiteError(suite);
    }
  }

  /// Encodes this RING body to bytes according to the wire specification.
  Uint8List encode() {
    final expectedTotalLen = 1 + 1 + 32 + 32 + kemCt.length + 64;
    final out = Uint8List(expectedTotalLen);
    var offset = 0;
    out[offset++] = version;
    out[offset++] = suite;
    out.setRange(offset, offset + 32, callerWallet);
    offset += 32;
    out.setRange(offset, offset + 32, ephX25519);
    offset += 32;
    if (kemCt.isNotEmpty) {
      out.setRange(offset, offset + kemCt.length, kemCt);
      offset += kemCt.length;
    }
    out.setRange(offset, offset + 64, bindingSig);
    return out;
  }

  /// Decodes a RING body from raw bytes with strict checks.
  factory RingBody.decode(Uint8List bytes) {
    if (bytes.length < 2) {
      throw const TruncatedDataError('RING body header');
    }
    final version = bytes[0];
    if (version != protoVersion) {
      throw InvalidVersionError(version);
    }
    final suite = bytes[1];
    final expectedKemCtLen = _expectedKemCtLength(suite);
    final expectedTotalLen = 1 + 1 + 32 + 32 + expectedKemCtLen + 64;

    if (bytes.length < expectedTotalLen) {
      throw TruncatedDataError(
        'RING body: expected $expectedTotalLen bytes, got ${bytes.length}',
      );
    }
    if (bytes.length > expectedTotalLen) {
      throw TrailingBytesError(bytes.length - expectedTotalLen);
    }

    var offset = 2;
    final callerWallet = Uint8List.sublistView(bytes, offset, offset + 32);
    offset += 32;
    final ephX25519 = Uint8List.sublistView(bytes, offset, offset + 32);
    offset += 32;
    final kemCt = Uint8List.sublistView(
      bytes,
      offset,
      offset + expectedKemCtLen,
    );
    offset += expectedKemCtLen;
    final bindingSig = Uint8List.sublistView(bytes, offset, offset + 64);

    return RingBody(
      version: version,
      suite: suite,
      callerWallet: callerWallet,
      ephX25519: ephX25519,
      kemCt: kemCt,
      bindingSig: bindingSig,
    );
  }

  /// Computes the 32-byte digest that `bindingSig` must sign/verify.
  ///
  /// Formula: `H("slotline/ring/v1" || call_id || signer || suite || eph_x25519 || H(kem_ct))`
  Uint8List computeBindingDigest({
    required Uint8List callId,
    required Uint8List signer,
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
    final kemCtHash = sha256.convert(kemCt).bytes;

    final buffer = Uint8List(
      DomainLabels.ringBytes.length + callIdLen + 32 + 1 + 32 + 32,
    );
    var offset = 0;
    buffer.setRange(
      offset,
      offset + DomainLabels.ringBytes.length,
      DomainLabels.ringBytes,
    );
    offset += DomainLabels.ringBytes.length;
    buffer.setRange(offset, offset + callIdLen, callId);
    offset += callIdLen;
    buffer.setRange(offset, offset + 32, signer);
    offset += 32;
    buffer[offset++] = suite;
    buffer.setRange(offset, offset + 32, ephX25519);
    offset += 32;
    buffer.setRange(offset, offset + 32, kemCtHash);

    return Uint8List.fromList(sha256.convert(buffer).bytes);
  }
}
