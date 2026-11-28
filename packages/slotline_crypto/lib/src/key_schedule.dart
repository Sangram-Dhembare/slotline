import 'dart:typed_data';
import 'package:crypto/crypto.dart' hide Hmac;
import 'package:cryptography/cryptography.dart';
import 'package:slotline_protocol/slotline_protocol.dart';
import 'constant_time.dart';

/// Derived cryptographic session keys for one call.
final class SessionKeys {
  SessionKeys({
    required Uint8List kAb,
    required Uint8List kBa,
    required Uint8List kConfirm,
    required Uint8List keyConfirm,
    required Uint8List transcriptHash,
  }) : _kAb = Uint8List.fromList(kAb),
       _kBa = Uint8List.fromList(kBa),
       _kConfirm = Uint8List.fromList(kConfirm),
       _keyConfirm = Uint8List.fromList(keyConfirm),
       transcriptHash = Uint8List.fromList(transcriptHash);

  final Uint8List _kAb;
  final Uint8List _kBa;
  final Uint8List _kConfirm;
  final Uint8List _keyConfirm;
  final Uint8List transcriptHash;

  bool _disposed = false;

  /// Audio encryption key from caller (Alice) to callee (Bob).
  Uint8List get kAb {
    if (_disposed) throw StateError('SessionKeys has been disposed');
    return _kAb;
  }

  /// Audio encryption key from callee (Bob) to caller (Alice).
  Uint8List get kBa {
    if (_disposed) throw StateError('SessionKeys has been disposed');
    return _kBa;
  }

  /// Key confirmation secret key.
  Uint8List get kConfirm {
    if (_disposed) throw StateError('SessionKeys has been disposed');
    return _kConfirm;
  }

  /// 32-byte key confirmation HMAC value sent in ANSWER.
  Uint8List get keyConfirm {
    if (_disposed) throw StateError('SessionKeys has been disposed');
    return _keyConfirm;
  }

  /// Zeroizes all session secrets and releases memory (SEC-17).
  void dispose() {
    if (!_disposed) {
      zeroize(_kAb);
      zeroize(_kBa);
      zeroize(_kConfirm);
      zeroize(_keyConfirm);
      zeroize(transcriptHash);
      _disposed = true;
    }
  }
}

/// Computes the 32-byte transcript hash `th`.
///
/// Formula: `H("slotline/v1/transcript" || call_id || ring_body || callee_wallet || e_b_pk)`
Uint8List computeTranscriptHash({
  required Uint8List callId,
  required Uint8List ringBodyBytes,
  required Uint8List calleeWallet,
  required Uint8List ephBobPk,
}) {
  final buffer = Uint8List(
    DomainLabels.transcriptBytes.length +
        callIdLen +
        ringBodyBytes.length +
        32 +
        32,
  );
  var offset = 0;
  buffer.setRange(
    offset,
    offset + DomainLabels.transcriptBytes.length,
    DomainLabels.transcriptBytes,
  );
  offset += DomainLabels.transcriptBytes.length;
  buffer.setRange(offset, offset + callIdLen, callId);
  offset += callIdLen;
  buffer.setRange(offset, offset + ringBodyBytes.length, ringBodyBytes);
  offset += ringBodyBytes.length;
  buffer.setRange(offset, offset + 32, calleeWallet);
  offset += 32;
  buffer.setRange(offset, offset + 32, ephBobPk);

  return Uint8List.fromList(sha256.convert(buffer).bytes);
}

/// Derives Slotline session keys according to the key schedule in PROTOCOL.md section 7.
Future<SessionKeys> deriveSessionKeys({
  required Uint8List callId,
  required Uint8List ringBodyBytes,
  required Uint8List calleeWallet,
  required Uint8List ephBobPk,
  required Uint8List ss1,
  Uint8List? ssPq,
  required Uint8List ss2,
}) async {
  // 1. Transcript hash
  final th = computeTranscriptHash(
    callId: callId,
    ringBodyBytes: ringBodyBytes,
    calleeWallet: calleeWallet,
    ephBobPk: ephBobPk,
  );

  // 2. IKM = ss1 || ss_pq || ss2
  final ikmLen = ss1.length + (ssPq?.length ?? 0) + ss2.length;
  final ikm = Uint8List(ikmLen);
  var ikmOffset = 0;
  ikm.setRange(ikmOffset, ikmOffset + ss1.length, ss1);
  ikmOffset += ss1.length;
  if (ssPq != null && ssPq.isNotEmpty) {
    ikm.setRange(ikmOffset, ikmOffset + ssPq.length, ssPq);
    ikmOffset += ssPq.length;
  }
  ikm.setRange(ikmOffset, ikmOffset + ss2.length, ss2);

  // 3. HKDF derivations
  final hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);

  final kAbKey = await hkdf.deriveKey(
    secretKey: SecretKey(ikm),
    nonce: th,
    info: DomainLabels.kAbBytes,
  );
  final kAb = Uint8List.fromList(await kAbKey.extractBytes());

  final kBaKey = await hkdf.deriveKey(
    secretKey: SecretKey(ikm),
    nonce: th,
    info: DomainLabels.kBaBytes,
  );
  final kBa = Uint8List.fromList(await kBaKey.extractBytes());

  final kConfirmKey = await hkdf.deriveKey(
    secretKey: SecretKey(ikm),
    nonce: th,
    info: DomainLabels.confirmBytes,
  );
  final kConfirm = Uint8List.fromList(await kConfirmKey.extractBytes());

  // 4. key_confirm = HMAC-SHA-256(k_confirm, "slotline/v1/answer" || th)
  final hmac = Hmac.sha256();
  final answerMsg = Uint8List(
    DomainLabels.answerConfirmBytes.length + th.length,
  );
  answerMsg.setRange(
    0,
    DomainLabels.answerConfirmBytes.length,
    DomainLabels.answerConfirmBytes,
  );
  answerMsg.setRange(
    DomainLabels.answerConfirmBytes.length,
    answerMsg.length,
    th,
  );

  final mac = await hmac.calculateMac(
    answerMsg,
    secretKey: SecretKey(kConfirm),
  );
  final keyConfirm = Uint8List.fromList(mac.bytes);

  return SessionKeys(
    kAb: kAb,
    kBa: kBa,
    kConfirm: kConfirm,
    keyConfirm: keyConfirm,
    transcriptHash: th,
  );
}
