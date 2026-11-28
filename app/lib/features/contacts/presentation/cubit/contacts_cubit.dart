import 'dart:async';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:slotline_crypto/slotline_crypto.dart';

import '../../../../core/result/result.dart';
import '../../domain/models/contact.dart';
import '../../domain/repositories/contacts_repository.dart';
import 'contacts_state.dart';

/// Cubit managing contacts list, QR card adding, and own card distribution.
class ContactsCubit extends Cubit<ContactsState> {
  ContactsCubit({required ContactsRepository contactsRepository})
    : _contactsRepository = contactsRepository,
      super(const ContactsState()) {
    _subscription = _contactsRepository.watch().listen((List<Contact> list) {
      emit(state.copyWith(status: ContactsStatus.loaded, contacts: list));
    });
  }

  final ContactsRepository _contactsRepository;
  StreamSubscription<List<Contact>>? _subscription;

  /// Loads initial contact list and generates own contact card.
  Future<void> loadContacts() async {
    emit(state.copyWith(status: ContactsStatus.loading));

    final Result<ContactCard> cardResult = await _contactsRepository.myCard();
    if (cardResult.isOk) {
      emit(
        state.copyWith(
          status: ContactsStatus.loaded,
          myCard: cardResult.unwrap(),
        ),
      );
    } else {
      emit(
        state.copyWith(
          status: ContactsStatus.error,
          failure: (cardResult as Err<ContactCard>).failure,
        ),
      );
    }
  }

  /// Adds a new contact by verifying their card URI (SEC-14).
  Future<void> addContactFromUri(String cardUri, {String? customName}) async {
    final Result<Contact> result = await _contactsRepository.addFromCardText(
      cardUri,
      customName: customName,
    );

    if (result.isErr) {
      emit(state.copyWith(failure: (result as Err<Contact>).failure));
    }
  }

  /// Removes contact by ID.
  Future<void> deleteContact(String id) async {
    await _contactsRepository.remove(id);
  }

  @override
  Future<void> close() async {
    await _subscription?.cancel();
    return super.close();
  }
}
