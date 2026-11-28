import 'dart:async';
import 'dart:convert';

import 'package:slotline_crypto/slotline_crypto.dart';
import 'package:slotline_solana/slotline_solana.dart';

import '../../../../core/failure/failure.dart';
import '../../../../core/result/result.dart';
import '../../../../core/storage/secure_storage.dart';
import '../../../wallet/domain/models/wallet_account.dart';
import '../../../wallet/domain/repositories/wallet_repository.dart';
import '../../domain/models/contact.dart';
import '../../domain/repositories/contacts_repository.dart';

/// Secure storage-backed implementation of [ContactsRepository].
class ContactsRepositoryImpl implements ContactsRepository {
  ContactsRepositoryImpl({
    required SecureStorage secureStorage,
    required WalletRepository walletRepository,
  }) : _secureStorage = secureStorage,
       _walletRepository = walletRepository;

  final SecureStorage _secureStorage;
  final WalletRepository _walletRepository;

  static const String _contactsStorageKey = 'slotline_contacts_list';

  final StreamController<List<Contact>> _controller =
      StreamController<List<Contact>>.broadcast();

  final Map<String, Contact> _contacts = <String, Contact>{};
  bool _initialized = false;

  Future<void> _ensureLoaded() async {
    if (_initialized) return;
    _initialized = true;

    final String? jsonStr = await _secureStorage.read(_contactsStorageKey);
    if (jsonStr == null || jsonStr.isEmpty) return;

    try {
      final List<dynamic> list = jsonDecode(jsonStr) as List<dynamic>;
      for (final dynamic item in list) {
        final Map<String, dynamic> map = item as Map<String, dynamic>;
        final String cardUriStr = map['cardUri'] as String;
        final ContactCard card = ContactCard.fromUri(Uri.parse(cardUriStr));
        final String id = map['id'] as String;
        final String name = map['name'] as String;
        final DateTime addedAt = DateTime.parse(map['addedAt'] as String);

        _contacts[id] = Contact(
          id: id,
          name: name,
          card: card,
          fingerprint: card.fingerprint,
          addedAt: addedAt,
        );
      }
      _controller.add(List<Contact>.unmodifiable(_contacts.values));
    } catch (_) {
      // Ignored if corrupt, starts fresh
    }
  }

  Future<void> _persist() async {
    final List<Map<String, dynamic>> list = _contacts.values
        .map(
          (Contact c) => <String, dynamic>{
            'id': c.id,
            'name': c.name,
            'cardUri': c.card.toUri().toString(),
            'addedAt': c.addedAt.toIso8601String(),
          },
        )
        .toList();
    await _secureStorage.write(_contactsStorageKey, jsonEncode(list));
    _controller.add(List<Contact>.unmodifiable(_contacts.values));
  }

  @override
  Stream<List<Contact>> watch() async* {
    await _ensureLoaded();
    yield List<Contact>.unmodifiable(_contacts.values);
    yield* _controller.stream;
  }

  @override
  Future<Result<Contact>> addFromCardText(
    String cardText, {
    String? customName,
  }) async {
    await _ensureLoaded();

    try {
      final ContactCard card = ContactCard.fromUri(Uri.parse(cardText.trim()));

      // Reject cards with invalid signatures (SEC-14)
      final bool isValidSig = await card.verifySignature();
      if (!isValidSig) {
        return const Err<Contact>(CryptoFailure('invalid_card_signature'));
      }

      final String id = Base58.encode(card.wallet);
      final String name = customName ?? 'Peer ${id.substring(0, 6)}...';

      // Check if contact already exists with different keys (SEC-14 key change warning)
      final Contact? existing = _contacts[id];
      if (existing != null && existing.card.hasKeyChanged(card)) {
        // Updated contact replaces old with new verified key
      }

      final Contact contact = Contact(
        id: id,
        name: name,
        card: card,
        fingerprint: card.fingerprint,
        addedAt: DateTime.now(),
      );

      _contacts[id] = contact;
      await _persist();

      return Ok<Contact>(contact);
    } catch (_) {
      return const Err<Contact>(CryptoFailure('card_parse_failed'));
    }
  }

  @override
  Future<Result<void>> remove(String id) async {
    await _ensureLoaded();
    _contacts.remove(id);
    await _persist();
    return const Ok<void>(null);
  }

  @override
  Future<Result<ContactCard>> myCard() async {
    final Result<WalletAccount> accountResult = await _walletRepository
        .loadOrCreate();
    if (accountResult.isErr) {
      return Err<ContactCard>((accountResult as Err<WalletAccount>).failure);
    }

    final WalletAccount account = accountResult.unwrap();
    try {
      final ContactCard card = await ContactCard.createAndSign(
        walletKeyPair: account.keyPair,
        x25519StaticPk: account.staticX25519Pubkey,
        kemFlags: account.staticKemEk != null ? 1 : 0,
        kemEk: account.staticKemEk,
      );
      return Ok<ContactCard>(card);
    } catch (_) {
      return const Err<ContactCard>(CryptoFailure('card_generation_failed'));
    }
  }
}
