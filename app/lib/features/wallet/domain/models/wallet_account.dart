import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import 'package:equatable/equatable.dart';
import 'package:slotline_crypto/slotline_crypto.dart';

/// Cryptographic wallet account holding signing, static DH, and post-quantum KEM keypairs.
final class WalletAccount extends Equatable {
  const WalletAccount({
    required this.walletAddress,
    required this.walletPubkey,
    required this.keyPair,
    required this.staticX25519KeyPair,
    required this.staticX25519Pubkey,
    this.staticKemKeyPair,
  });

  /// Base58 encoded Solana wallet address.
  final String walletAddress;

  /// Raw 32-byte Ed25519 public key.
  final Uint8List walletPubkey;

  /// Ed25519 keypair for transaction signing and binding signatures.
  final SimpleKeyPair keyPair;

  /// Static X25519 keypair for contact cards and incoming call key agreement.
  final SimpleKeyPair staticX25519KeyPair;

  /// Raw 32-byte static X25519 public key.
  final Uint8List staticX25519Pubkey;

  /// Static ML-KEM-512 post-quantum keypair (NIST FIPS 203).
  final MlKemKeyPair? staticKemKeyPair;

  Uint8List? get staticKemEk => staticKemKeyPair?.encapsulationKey;
  Uint8List? get staticKemDk => staticKemKeyPair?.decapsulationKey;

  @override
  List<Object?> get props => <Object?>[
    walletAddress,
    walletPubkey,
    staticX25519Pubkey,
    staticKemKeyPair?.encapsulationKey,
  ];
}
