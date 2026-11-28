import 'dart:convert';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart';
import 'package:slotline_protocol/slotline_protocol.dart';
import 'constant_time.dart';
import 'errors.dart';

/// Contact card representing a participant's static public keys and identity (SEC-18).
///
/// Wire layout:
/// `version[1]=1 || wallet[32] || x25519_static_pk[32] || kem_flags[1] || kem_ek[...] || sig[64]`
final class ContactCard {
  ContactCard({
    this.version = protoVersion,
    required Uint8List wallet,
    required Uint8List x25519StaticPk,
    required this.kemFlags,
    Uint8List? kemEk,
    required Uint8List sig,
  }) : wallet = Uint8List.fromList(wallet),
       x25519StaticPk = Uint8List.fromList(x25519StaticPk),
       kemEk = kemEk != null ? Uint8List.fromList(kemEk) : Uint8List(0),
       sig = Uint8List.fromList(sig) {
    if (version != protoVersion) {
      throw InvalidCardError('Unsupported version: $version');
    }
    if (this.wallet.length != 32) {
      throw InvalidCardError(
        'Wallet length must be 32 bytes, got ${this.wallet.length}',
      );
    }
    if (this.x25519StaticPk.length != 32) {
      throw InvalidCardError(
        'x25519StaticPk must be 32 bytes, got ${this.x25519StaticPk.length}',
      );
    }
    final expectedEkLen = expectedKemEkLength(kemFlags);
    if (this.kemEk.length != expectedEkLen) {
      throw InvalidCardError(
        'kemEk length must be $expectedEkLen for flags $kemFlags, '
        'got ${this.kemEk.length}',
      );
    }
    if (this.sig.length != 64) {
      throw InvalidCardError(
        'Signature length must be 64 bytes, got ${this.sig.length}',
      );
    }
  }

  /// Version byte (must be 1).
  final int version;

  /// Solana wallet public key (Ed25519, 32 bytes).
  final Uint8List wallet;

  /// Static X25519 public key for incoming call key exchange (32 bytes).
  final Uint8List x25519StaticPk;

  /// Post-quantum KEM flags: 0 (none), 1 (ML-KEM-512), 2 (ML-KEM-768).
  final int kemFlags;

  /// Static KEM encapsulation key (0, 800, or 1184 bytes).
  final Uint8List kemEk;

  /// Ed25519 signature by [wallet] over the card digest (64 bytes).
  final Uint8List sig;

  /// Returns the expected length of [kemEk] for a given [flags] byte.
  static int expectedKemEkLength(int flags) {
    switch (flags) {
      case 0:
        return 0;
      case 1:
        return 800;
      case 2:
        return 1184;
      default:
        throw InvalidCardError('Unsupported kemFlags: $flags');
    }
  }

  /// Computes the 32-byte digest to be signed or verified for this contact card.
  ///
  /// Digest: `H("slotline/contact/v1" || version || wallet || x25519_pk || flags || kem_ek)`
  static Uint8List computeDigest({
    required int version,
    required Uint8List wallet,
    required Uint8List x25519StaticPk,
    required int kemFlags,
    required Uint8List kemEk,
  }) {
    final buffer = Uint8List(
      DomainLabels.contactBytes.length + 1 + 32 + 32 + 1 + kemEk.length,
    );
    var offset = 0;
    buffer.setRange(
      offset,
      offset + DomainLabels.contactBytes.length,
      DomainLabels.contactBytes,
    );
    offset += DomainLabels.contactBytes.length;
    buffer[offset++] = version;
    buffer.setRange(offset, offset + 32, wallet);
    offset += 32;
    buffer.setRange(offset, offset + 32, x25519StaticPk);
    offset += 32;
    buffer[offset++] = kemFlags;
    if (kemEk.isNotEmpty) {
      buffer.setRange(offset, offset + kemEk.length, kemEk);
    }
    return Uint8List.fromList(sha256.convert(buffer).bytes);
  }

  /// Signs and creates a new [ContactCard] using the wallet's Ed25519 key pair.
  static Future<ContactCard> createAndSign({
    required SimpleKeyPair walletKeyPair,
    required Uint8List x25519StaticPk,
    int kemFlags = 0,
    Uint8List? kemEk,
  }) async {
    final pubKey = await walletKeyPair.extractPublicKey();
    final walletBytes = Uint8List.fromList(pubKey.bytes);
    final ek = kemEk ?? Uint8List(0);

    final digest = computeDigest(
      version: protoVersion,
      wallet: walletBytes,
      x25519StaticPk: x25519StaticPk,
      kemFlags: kemFlags,
      kemEk: ek,
    );

    final ed25519 = Ed25519();
    final signature = await ed25519.sign(digest, keyPair: walletKeyPair);

    return ContactCard(
      version: protoVersion,
      wallet: walletBytes,
      x25519StaticPk: x25519StaticPk,
      kemFlags: kemFlags,
      kemEk: ek,
      sig: Uint8List.fromList(signature.bytes),
    );
  }

  /// Verifies the card's Ed25519 signature against [wallet].
  Future<bool> verifySignature() async {
    final digest = computeDigest(
      version: version,
      wallet: wallet,
      x25519StaticPk: x25519StaticPk,
      kemFlags: kemFlags,
      kemEk: kemEk,
    );
    final ed25519 = Ed25519();
    return ed25519.verify(
      digest,
      signature: Signature(
        sig,
        publicKey: SimplePublicKey(wallet, type: KeyPairType.ed25519),
      ),
    );
  }

  /// Returns the card without signature bytes.
  Uint8List get cardWithoutSig {
    final bytes = Uint8List(1 + 32 + 32 + 1 + kemEk.length);
    var offset = 0;
    bytes[offset++] = version;
    bytes.setRange(offset, offset + 32, wallet);
    offset += 32;
    bytes.setRange(offset, offset + 32, x25519StaticPk);
    offset += 32;
    bytes[offset++] = kemFlags;
    if (kemEk.isNotEmpty) {
      bytes.setRange(offset, offset + kemEk.length, kemEk);
    }
    return bytes;
  }

  /// Human-readable fingerprint for out-of-band verification (SEC-18).
  ///
  /// Formula: `hex(sha256(card_without_sig)[0..10])` grouped in 4-character chunks.
  String get fingerprint {
    final hash = sha256.convert(cardWithoutSig).bytes;
    final buffer = StringBuffer();
    for (var i = 0; i < 10; i++) {
      buffer.write(hash[i].toRadixString(16).padLeft(2, '0'));
    }
    final hexStr = buffer.toString();
    return '${hexStr.substring(0, 4)}-${hexStr.substring(4, 8)}-'
        '${hexStr.substring(8, 12)}-${hexStr.substring(12, 16)}-'
        '${hexStr.substring(16, 20)}';
  }

  /// Serializes the contact card to raw binary bytes.
  Uint8List toBytes() {
    final bytes = Uint8List(1 + 32 + 32 + 1 + kemEk.length + 64);
    var offset = 0;
    bytes[offset++] = version;
    bytes.setRange(offset, offset + 32, wallet);
    offset += 32;
    bytes.setRange(offset, offset + 32, x25519StaticPk);
    offset += 32;
    bytes[offset++] = kemFlags;
    if (kemEk.isNotEmpty) {
      bytes.setRange(offset, offset + kemEk.length, kemEk);
      offset += kemEk.length;
    }
    bytes.setRange(offset, offset + 64, sig);
    return bytes;
  }

  /// Encodes the card as a `slotline://c/1/<base64url>` URI without padding.
  Uri toUri() {
    final b64 = base64Url.encode(toBytes()).replaceAll('=', '');
    return Uri.parse('slotline://c/1/$b64');
  }

  /// Decodes a contact card from raw binary bytes with strict checks.
  factory ContactCard.fromBytes(Uint8List bytes) {
    if (bytes.length < 1 + 32 + 32 + 1 + 64) {
      throw const InvalidCardError('Contact card bytes too short');
    }
    var offset = 0;
    final version = bytes[offset++];
    if (version != protoVersion) {
      throw InvalidCardError('Unsupported version: $version');
    }
    final wallet = Uint8List.sublistView(bytes, offset, offset + 32);
    offset += 32;
    final x25519Pk = Uint8List.sublistView(bytes, offset, offset + 32);
    offset += 32;
    final flags = bytes[offset++];
    final ekLen = expectedKemEkLength(flags);
    if (bytes.length != 1 + 32 + 32 + 1 + ekLen + 64) {
      throw InvalidCardError(
        'Card length mismatch: expected ${1 + 32 + 32 + 1 + ekLen + 64}, '
        'got ${bytes.length}',
      );
    }
    final kemEk = ekLen > 0
        ? Uint8List.sublistView(bytes, offset, offset + ekLen)
        : Uint8List(0);
    offset += ekLen;
    final sig = Uint8List.sublistView(bytes, offset, offset + 64);
    return ContactCard(
      version: version,
      wallet: wallet,
      x25519StaticPk: x25519Pk,
      kemFlags: flags,
      kemEk: kemEk,
      sig: sig,
    );
  }

  /// Decodes a contact card from a `slotline://c/1/...` URI.
  factory ContactCard.fromUri(Uri uri) {
    final uriStr = uri.toString();
    const prefix = 'slotline://c/1/';
    if (!uriStr.startsWith(prefix)) {
      throw InvalidCardError('Invalid URI scheme or prefix: $uriStr');
    }
    final encoded = uriStr.substring(prefix.length);
    var padded = encoded;
    final remainder = padded.length % 4;
    if (remainder != 0) {
      padded += '=' * (4 - remainder);
    }
    try {
      final decoded = base64Url.decode(padded);
      return ContactCard.fromBytes(Uint8List.fromList(decoded));
    } on FormatException catch (e) {
      throw InvalidCardError('Base64url decode error: ${e.message}');
    }
  }

  /// Returns true if this card has different keys than [other] (key change warning).
  bool hasKeyChanged(ContactCard other) {
    return !constantTimeEquals(wallet, other.wallet) ||
        !constantTimeEquals(x25519StaticPk, other.x25519StaticPk) ||
        kemFlags != other.kemFlags ||
        !constantTimeEquals(kemEk, other.kemEk);
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ContactCard &&
          version == other.version &&
          kemFlags == other.kemFlags &&
          constantTimeEquals(wallet, other.wallet) &&
          constantTimeEquals(x25519StaticPk, other.x25519StaticPk) &&
          constantTimeEquals(kemEk, other.kemEk) &&
          constantTimeEquals(sig, other.sig);

  @override
  int get hashCode => Object.hash(
    version,
    kemFlags,
    Object.hashAll(wallet),
    Object.hashAll(x25519StaticPk),
    Object.hashAll(kemEk),
    Object.hashAll(sig),
  );
}
