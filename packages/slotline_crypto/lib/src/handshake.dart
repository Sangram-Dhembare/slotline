import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart';
import 'package:slotline_protocol/slotline_protocol.dart';
import 'aead.dart';
import 'constant_time.dart';
import 'contact_card.dart';
import 'errors.dart';
import 'key_schedule.dart';
import 'ml_kem.dart';

/// Generates a CSPRNG-backed 8-byte call identifier (SEC-05).
Uint8List generateCallId() {
  final rng = Random.secure();
  final id = Uint8List(callIdLen);
  for (var i = 0; i < callIdLen; i++) {
    id[i] = rng.nextInt(256);
  }
  return id;
}

/// Computes the 32-byte binding hash for a RING message (SEC-16).
///
/// Format: `H("slotline/ring/v1" || call_id || signer || suite || eph_x25519 || kem_ct)`
Uint8List computeRingBindingHash({
  required Uint8List callId,
  required Uint8List signer,
  required int suite,
  required Uint8List ephX25519,
  required Uint8List kemCt,
}) {
  final buffer = Uint8List(
    DomainLabels.ringBytes.length + 8 + 32 + 1 + 32 + kemCt.length,
  );
  var offset = 0;
  buffer.setRange(
    offset,
    offset + DomainLabels.ringBytes.length,
    DomainLabels.ringBytes,
  );
  offset += DomainLabels.ringBytes.length;
  buffer.setRange(offset, offset + 8, callId);
  offset += 8;
  buffer.setRange(offset, offset + 32, signer);
  offset += 32;
  buffer[offset++] = suite;
  buffer.setRange(offset, offset + 32, ephX25519);
  offset += 32;
  if (kemCt.isNotEmpty) {
    buffer.setRange(offset, offset + kemCt.length, kemCt);
    offset += kemCt.length;
  }
  return Uint8List.fromList(sha256.convert(buffer).bytes);
}

/// Computes the 32-byte binding hash for an ANSWER message (SEC-16).
///
/// Format: `H("slotline/answer/v1" || call_id || signer || eph_x25519 || key_confirm || ring_body)`
Uint8List computeAnswerBindingHash({
  required Uint8List callId,
  required Uint8List signer,
  required Uint8List ephX25519,
  required Uint8List keyConfirm,
  required Uint8List ringBodyBytes,
}) {
  final buffer = Uint8List(
    DomainLabels.answerBytes.length + 8 + 32 + 32 + 32 + ringBodyBytes.length,
  );
  var offset = 0;
  buffer.setRange(
    offset,
    offset + DomainLabels.answerBytes.length,
    DomainLabels.answerBytes,
  );
  offset += DomainLabels.answerBytes.length;
  buffer.setRange(offset, offset + 8, callId);
  offset += 8;
  buffer.setRange(offset, offset + 32, signer);
  offset += 32;
  buffer.setRange(offset, offset + 32, ephX25519);
  offset += 32;
  buffer.setRange(offset, offset + 32, keyConfirm);
  offset += 32;
  buffer.setRange(offset, offset + ringBodyBytes.length, ringBodyBytes);
  offset += ringBodyBytes.length;
  return Uint8List.fromList(sha256.convert(buffer).bytes);
}

/// Computes X25519 shared secret with non-zero check (SEC-01).
///
/// Rejects all-zero shared secrets (low-order points).
Future<Uint8List> computeX25519SharedSecret({
  required SimpleKeyPair keyPair,
  required Uint8List remotePk,
}) async {
  if (remotePk.length != 32) {
    throw InvalidLengthError(
      field: 'remotePk',
      expected: 32,
      actual: remotePk.length,
    );
  }
  try {
    final x25519 = X25519();
    final ssKey = await x25519.sharedSecretKey(
      keyPair: keyPair,
      remotePublicKey: SimplePublicKey(remotePk, type: KeyPairType.x25519),
    );
    final ss = Uint8List.fromList(await ssKey.extractBytes());
    var acc = 0;
    for (var i = 0; i < ss.length; i++) {
      acc |= ss[i];
    }
    if (acc == 0) {
      throw const LowOrderKeyError();
    }
    return ss;
  } catch (e) {
    if (e is LowOrderKeyError) rethrow;
    throw const LowOrderKeyError();
  }
}

/// Result of an established handshake ready for audio transmission.
final class HandshakeResult {
  const HandshakeResult({required this.sealer, required this.sessionKeys});

  /// Bidirectional AEAD audio sealer.
  final Sealer sealer;

  /// Derived session keys.
  final SessionKeys sessionKeys;
}

/// Result of callee responding to a RING.
final class BobHandshakeResult {
  const BobHandshakeResult({
    required this.answerBody,
    required this.sealer,
    required this.sessionKeys,
  });

  /// The ANSWER message body to send on-chain.
  final AnswerBody answerBody;

  /// Callee audio sealer (sends with k_ba, receives with k_ab).
  final Sealer sealer;

  /// Derived session keys.
  final SessionKeys sessionKeys;
}

/// State kept by Alice (caller) while waiting for callee ANSWER.
final class AliceHandshakeSession {
  AliceHandshakeSession({
    required this.callId,
    required this.callerSigner,
    required this.callerWallet,
    required this.calleeCard,
    required this.ephKeyPair,
    required this.ephPk,
    required this.ss1,
    this.ssPq,
    required this.ringBody,
  });

  final Uint8List callId;
  final Uint8List callerSigner;
  final Uint8List callerWallet;
  final ContactCard calleeCard;
  final SimpleKeyPair ephKeyPair;
  final Uint8List ephPk;
  final Uint8List ss1;
  final Uint8List? ssPq;
  final RingBody ringBody;

  bool _completed = false;

  /// Completes the handshake upon receipt of [answerBody] from [calleeSigner].
  Future<HandshakeResult> complete({
    required AnswerBody answerBody,
    required Uint8List calleeSigner,
  }) async {
    if (_completed) throw StateError('Handshake already completed');
    _completed = true;

    if (!constantTimeEquals(answerBody.calleeWallet, calleeCard.wallet)) {
      throw const InvalidSignatureError('callee wallet mismatch');
    }

    final answerHash = computeAnswerBindingHash(
      callId: callId,
      signer: calleeSigner,
      ephX25519: answerBody.ephX25519,
      keyConfirm: answerBody.keyConfirm,
      ringBodyBytes: ringBody.encode(),
    );

    final ed25519 = Ed25519();
    final validSig = await ed25519.verify(
      answerHash,
      signature: Signature(
        answerBody.bindingSig,
        publicKey: SimplePublicKey(
          answerBody.calleeWallet,
          type: KeyPairType.ed25519,
        ),
      ),
    );
    if (!validSig) {
      throw const InvalidSignatureError('ANSWER binding signature');
    }

    final ss2 = await computeX25519SharedSecret(
      keyPair: ephKeyPair,
      remotePk: answerBody.ephX25519,
    );

    final sessionKeys = await deriveSessionKeys(
      callId: callId,
      ringBodyBytes: ringBody.encode(),
      calleeWallet: answerBody.calleeWallet,
      ephBobPk: answerBody.ephX25519,
      ss1: ss1,
      ssPq: ssPq,
      ss2: ss2,
    );

    if (!constantTimeEquals(sessionKeys.keyConfirm, answerBody.keyConfirm)) {
      sessionKeys.dispose();
      throw const KeyConfirmationFailedError();
    }

    final sealer = ChaCha20Poly1305Sealer(
      sendKey: sessionKeys.kAb,
      receiveKey: sessionKeys.kBa,
      callId: callId,
      mySigner: callerSigner,
      peerSigner: calleeSigner,
    );

    return HandshakeResult(sealer: sealer, sessionKeys: sessionKeys);
  }
}

/// Initiates a call handshake from caller (Alice) to callee (Bob).
Future<AliceHandshakeSession> initiateRing({
  required Uint8List callId,
  required Uint8List callerSigner,
  required SimpleKeyPair callerWalletKeyPair,
  required ContactCard calleeCard,
  SimpleKeyPair? callerEphKeyPair,
  int suite = suiteX25519,
}) async {
  if (suite != suiteX25519 && suite != suiteX25519MlKem512) {
    throw UnsupportedSuiteError(suite);
  }

  final ephA = callerEphKeyPair ?? await X25519().newKeyPair();
  final ephAPk = Uint8List.fromList((await ephA.extractPublicKey()).bytes);

  final ss1 = await computeX25519SharedSecret(
    keyPair: ephA,
    remotePk: calleeCard.x25519StaticPk,
  );

  var kemCt = Uint8List(0);
  Uint8List? ssPq;

  if (suite == suiteX25519MlKem512) {
    if (calleeCard.kemEk.length != 800) {
      throw const InvalidCardError(
        'Recipient card missing valid 800-byte ML-KEM-512 encapsulation key',
      );
    }
    final encaps = MlKem512.encapsulate(calleeCard.kemEk);
    kemCt = encaps.ciphertext;
    ssPq = encaps.sharedSecret;
  }

  final callerWalletPk = Uint8List.fromList(
    (await callerWalletKeyPair.extractPublicKey()).bytes,
  );

  final ringHash = computeRingBindingHash(
    callId: callId,
    signer: callerSigner,
    suite: suite,
    ephX25519: ephAPk,
    kemCt: kemCt,
  );

  final ed25519 = Ed25519();
  final ringSig = await ed25519.sign(ringHash, keyPair: callerWalletKeyPair);

  final ringBody = RingBody(
    suite: suite,
    callerWallet: callerWalletPk,
    ephX25519: ephAPk,
    kemCt: kemCt,
    bindingSig: Uint8List.fromList(ringSig.bytes),
  );

  return AliceHandshakeSession(
    callId: callId,
    callerSigner: callerSigner,
    callerWallet: callerWalletPk,
    calleeCard: calleeCard,
    ephKeyPair: ephA,
    ephPk: ephAPk,
    ss1: ss1,
    ssPq: ssPq,
    ringBody: ringBody,
  );
}

/// Callee (Bob) responds to an incoming RING message.
Future<BobHandshakeResult> respondToRing({
  required RingBody ringBody,
  required Uint8List callId,
  required Uint8List callerSigner,
  required Uint8List calleeSigner,
  required SimpleKeyPair calleeWalletKeyPair,
  required SimpleKeyPair calleeStaticX25519KeyPair,
  Uint8List? calleeStaticKemDk,
  SimpleKeyPair? calleeEphKeyPair,
}) async {
  if (ringBody.suite != suiteX25519 && ringBody.suite != suiteX25519MlKem512) {
    throw UnsupportedSuiteError(ringBody.suite);
  }

  Uint8List? ssPq;
  if (ringBody.suite == suiteX25519MlKem512) {
    if (calleeStaticKemDk == null || calleeStaticKemDk.length != 1632) {
      throw ArgumentError(
        'ML-KEM-512 decapsulation key (1632 bytes) required for suite 2',
      );
    }
    ssPq = MlKem512.decapsulate(calleeStaticKemDk, ringBody.kemCt);
  }

  final ringHash = computeRingBindingHash(
    callId: callId,
    signer: callerSigner,
    suite: ringBody.suite,
    ephX25519: ringBody.ephX25519,
    kemCt: ringBody.kemCt,
  );

  final ed25519 = Ed25519();
  final validSig = await ed25519.verify(
    ringHash,
    signature: Signature(
      ringBody.bindingSig,
      publicKey: SimplePublicKey(
        ringBody.callerWallet,
        type: KeyPairType.ed25519,
      ),
    ),
  );
  if (!validSig) {
    throw const InvalidSignatureError('RING binding signature');
  }

  final ss1 = await computeX25519SharedSecret(
    keyPair: calleeStaticX25519KeyPair,
    remotePk: ringBody.ephX25519,
  );

  final ephB = calleeEphKeyPair ?? await X25519().newKeyPair();
  final ephBPk = Uint8List.fromList((await ephB.extractPublicKey()).bytes);

  final ss2 = await computeX25519SharedSecret(
    keyPair: ephB,
    remotePk: ringBody.ephX25519,
  );

  final calleeWalletPk = Uint8List.fromList(
    (await calleeWalletKeyPair.extractPublicKey()).bytes,
  );

  final sessionKeys = await deriveSessionKeys(
    callId: callId,
    ringBodyBytes: ringBody.encode(),
    calleeWallet: calleeWalletPk,
    ephBobPk: ephBPk,
    ss1: ss1,
    ssPq: ssPq,
    ss2: ss2,
  );

  final answerHash = computeAnswerBindingHash(
    callId: callId,
    signer: calleeSigner,
    ephX25519: ephBPk,
    keyConfirm: sessionKeys.keyConfirm,
    ringBodyBytes: ringBody.encode(),
  );
  final answerSig = await ed25519.sign(
    answerHash,
    keyPair: calleeWalletKeyPair,
  );

  final answerBody = AnswerBody(
    calleeWallet: calleeWalletPk,
    ephX25519: ephBPk,
    keyConfirm: sessionKeys.keyConfirm,
    bindingSig: Uint8List.fromList(answerSig.bytes),
  );

  final sealer = ChaCha20Poly1305Sealer(
    sendKey: sessionKeys.kBa,
    receiveKey: sessionKeys.kAb,
    callId: callId,
    mySigner: calleeSigner,
    peerSigner: callerSigner,
  );

  return BobHandshakeResult(
    answerBody: answerBody,
    sealer: sealer,
    sessionKeys: sessionKeys,
  );
}
