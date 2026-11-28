import 'package:equatable/equatable.dart';
import 'package:slotline_crypto/slotline_crypto.dart';

/// Contact entity representing a verified Slotline peer.
final class Contact extends Equatable {
  const Contact({
    required this.id,
    required this.name,
    required this.card,
    required this.fingerprint,
    required this.addedAt,
  });

  /// Unique identifier (Base58 wallet address).
  final String id;

  /// User-assigned contact display name.
  final String name;

  /// Cryptographic contact card with verified Ed25519 signature.
  final ContactCard card;

  /// Formatted 20-character key fingerprint (xxxx-xxxx-xxxx-xxxx-xxxx) for out-of-band verification (SEC-18).
  final String fingerprint;

  /// Timestamp when contact was added.
  final DateTime addedAt;

  @override
  List<Object?> get props => <Object?>[id, name, card, fingerprint, addedAt];
}
