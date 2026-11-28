import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import 'package:slotline_protocol/slotline_protocol.dart';
import 'constant_time.dart';
import 'errors.dart';

/// Abstract port for audio batch sealing and opening.
abstract interface class Sealer {
  /// Seals a plaintext batch with per-direction key, counter-based nonce, and AAD.
  Future<Uint8List> seal({required int seq, required Uint8List batch});

  /// Opens a sealed payload, verifying the AEAD tag and AAD.
  ///
  /// Returns `null` on MAC verification failure or corrupted ciphertext (fails closed).
  Future<Uint8List?> open({required int seq, required Uint8List sealed});

  /// Zeroizes keys and releases memory (SEC-17).
  void dispose();
}

/// ChaCha20-Poly1305 implementation of [Sealer] (RFC 8439).
///
/// Nonce layout: `0x00000000 || seq_as_u64_LE` (12 bytes).
/// AAD layout: `tag[1]=0x03 || call_id[8] || signer[32] || seq[4 LE]` (45 bytes).
final class ChaCha20Poly1305Sealer implements Sealer {
  ChaCha20Poly1305Sealer({
    required Uint8List sendKey,
    required Uint8List receiveKey,
    required this.callId,
    required this.mySigner,
    required this.peerSigner,
  }) : _sendKeyBytes = Uint8List.fromList(sendKey),
       _receiveKeyBytes = Uint8List.fromList(receiveKey) {
    if (sendKey.length != 32) {
      throw const InvalidSignatureError('sendKey must be 32 bytes');
    }
    if (receiveKey.length != 32) {
      throw const InvalidSignatureError('receiveKey must be 32 bytes');
    }
    if (callId.length != callIdLen) {
      throw InvalidLengthError(
        field: 'callId',
        expected: callIdLen,
        actual: callId.length,
      );
    }
    if (mySigner.length != 32) {
      throw InvalidLengthError(
        field: 'mySigner',
        expected: 32,
        actual: mySigner.length,
      );
    }
    if (peerSigner.length != 32) {
      throw InvalidLengthError(
        field: 'peerSigner',
        expected: 32,
        actual: peerSigner.length,
      );
    }
  }

  final Uint8List _sendKeyBytes;
  final Uint8List _receiveKeyBytes;
  final Uint8List callId;
  final Uint8List mySigner;
  final Uint8List peerSigner;

  final Chacha20 _algorithm = Chacha20.poly1305Aead();
  bool _disposed = false;

  /// Builds the 12-byte nonce: 4 zero bytes followed by 8-byte little-endian sequence.
  static Uint8List buildNonce(int seq) {
    final nonce = Uint8List(12);
    final bd = ByteData.sublistView(nonce);
    bd.setUint64(4, seq, Endian.little);
    return nonce;
  }

  /// Builds the 45-byte AAD: `0x03 || call_id[8] || signer[32] || seq[4 LE]`.
  static Uint8List buildAad({
    required Uint8List callId,
    required Uint8List signer,
    required int seq,
  }) {
    final aad = Uint8List(1 + callIdLen + 32 + 4);
    aad[0] = tagAudio;
    aad.setRange(1, 1 + callIdLen, callId);
    aad.setRange(1 + callIdLen, 1 + callIdLen + 32, signer);
    final bd = ByteData.sublistView(aad);
    bd.setUint32(1 + callIdLen + 32, seq, Endian.little);
    return aad;
  }

  @override
  Future<Uint8List> seal({required int seq, required Uint8List batch}) async {
    if (_disposed) throw StateError('Sealer has been disposed');
    final nonce = buildNonce(seq);
    final aad = buildAad(callId: callId, signer: mySigner, seq: seq);

    final secretBox = await _algorithm.encrypt(
      batch,
      secretKey: SecretKey(_sendKeyBytes),
      nonce: nonce,
      aad: aad,
    );

    final sealed = Uint8List(secretBox.cipherText.length + 16);
    sealed.setRange(0, secretBox.cipherText.length, secretBox.cipherText);
    sealed.setRange(
      secretBox.cipherText.length,
      sealed.length,
      secretBox.mac.bytes,
    );
    return sealed;
  }

  @override
  Future<Uint8List?> open({required int seq, required Uint8List sealed}) async {
    if (_disposed) throw StateError('Sealer has been disposed');
    if (sealed.length < minSealedBytes || sealed.length > maxSealedBytes) {
      return null;
    }
    final nonce = buildNonce(seq);
    final aad = buildAad(callId: callId, signer: peerSigner, seq: seq);

    final cipherTextLen = sealed.length - 16;
    final cipherText = Uint8List.sublistView(sealed, 0, cipherTextLen);
    final macBytes = Uint8List.sublistView(sealed, cipherTextLen);

    final secretBox = SecretBox(cipherText, nonce: nonce, mac: Mac(macBytes));

    try {
      final decrypted = await _algorithm.decrypt(
        secretBox,
        secretKey: SecretKey(_receiveKeyBytes),
        aad: aad,
      );
      return Uint8List.fromList(decrypted);
    } catch (_) {
      // Fail closed on authentication or decryption failure (SEC-07)
      return null;
    }
  }

  @override
  void dispose() {
    if (!_disposed) {
      zeroize(_sendKeyBytes);
      zeroize(_receiveKeyBytes);
      _disposed = true;
    }
  }
}
