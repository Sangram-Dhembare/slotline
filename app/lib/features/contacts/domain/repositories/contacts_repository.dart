import 'package:slotline_crypto/slotline_crypto.dart';

import '../../../../core/result/result.dart';
import '../models/contact.dart';

/// Abstract domain repository for contact book and own contact card.
abstract interface class ContactsRepository {
  /// Reactive stream of verified contacts.
  Stream<List<Contact>> watch();

  /// Adds a contact by parsing and verifying a slotline:// contact card URI or text.
  Future<Result<Contact>> addFromCardText(
    String cardText, {
    String? customName,
  });

  /// Deletes a contact by ID.
  Future<Result<void>> remove(String id);

  /// Generates the local user's own signed [ContactCard].
  Future<Result<ContactCard>> myCard();
}
