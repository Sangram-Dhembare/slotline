import 'dart:typed_data';

import 'package:equatable/equatable.dart';
import 'package:slotline_protocol/slotline_protocol.dart';

import '../../../contacts/domain/models/contact.dart';
import '../../domain/models/call_models.dart';

/// Sealed events for the CallBloc state machine.
sealed class CallEvent extends Equatable {
  const CallEvent();

  @override
  List<Object?> get props => <Object?>[];
}

/// Outbound call requested by user to [contact].
final class CallRequested extends CallEvent {
  const CallRequested(this.contact);
  final Contact contact;

  @override
  List<Object?> get props => <Object?>[contact];
}

/// Inbound RING message received from inbox.
final class RingReceived extends CallEvent {
  const RingReceived(this.ring);
  final IncomingRing ring;

  @override
  List<Object?> get props => <Object?>[ring];
}

/// User accepted incoming call.
final class CallAccepted extends CallEvent {
  const CallAccepted();
}

/// User declined incoming call.
final class CallDeclined extends CallEvent {
  const CallDeclined();
}

/// Peer ANSWER message received on stream B->A.
final class AnswerReceived extends CallEvent {
  const AnswerReceived({required this.answer, required this.signer});
  final AnswerBody answer;
  final Uint8List signer;

  @override
  List<Object?> get props => <Object?>[answer, signer];
}

/// User requested manual hangup / termination.
final class HangupRequested extends CallEvent {
  const HangupRequested();
}

/// Peer HANGUP message received from stream.
final class HangupReceived extends CallEvent {
  const HangupReceived(this.reason);
  final HangupReason reason;

  @override
  List<Object?> get props => <Object?>[reason];
}

/// Signal received from CallEngine.
final class EngineSignalReceived extends CallEvent {
  const EngineSignalReceived(this.signal);
  final EngineSignal signal;

  @override
  List<Object?> get props => <Object?>[signal];
}

/// Managed timer elapsed.
final class TimeoutElapsed extends CallEvent {
  const TimeoutElapsed(this.kind);
  final CallTimeoutKind kind;

  @override
  List<Object?> get props => <Object?>[kind];
}

/// Resets CallBloc back to Idle after CallEnded.
final class Reset extends CallEvent {
  const Reset();
}
