import 'package:equatable/equatable.dart';
import 'package:slotline_crypto/slotline_crypto.dart';

import '../../../../core/failure/failure.dart';
import '../../domain/models/contact.dart';

enum ContactsStatus { initial, loading, loaded, error }

/// Immutable state for the contacts feature.
final class ContactsState extends Equatable {
  const ContactsState({
    this.status = ContactsStatus.initial,
    this.contacts = const <Contact>[],
    this.myCard,
    this.keyChangeWarning,
    this.failure,
  });

  final ContactsStatus status;
  final List<Contact> contacts;
  final ContactCard? myCard;

  /// Warning displayed when an existing contact's static key changed (SEC-14).
  final String? keyChangeWarning;

  final Failure? failure;

  ContactsState copyWith({
    ContactsStatus? status,
    List<Contact>? contacts,
    ContactCard? myCard,
    String? keyChangeWarning,
    Failure? failure,
  }) {
    return ContactsState(
      status: status ?? this.status,
      contacts: contacts ?? this.contacts,
      myCard: myCard ?? this.myCard,
      keyChangeWarning: keyChangeWarning,
      failure: failure ?? this.failure,
    );
  }

  @override
  List<Object?> get props => <Object?>[
    status,
    contacts,
    myCard,
    keyChangeWarning,
    failure,
  ];
}
