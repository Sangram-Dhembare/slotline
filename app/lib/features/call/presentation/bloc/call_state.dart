import 'package:equatable/equatable.dart';
import 'package:slotline_protocol/slotline_protocol.dart';

import '../../../../core/failure/failure.dart';
import '../../../contacts/domain/models/contact.dart';
import '../../domain/models/call_models.dart';

/// Sealed states for the CallBloc lifecycle state machine.
sealed class CallState extends Equatable {
  const CallState();

  @override
  List<Object?> get props => <Object?>[];
}

/// Idle: no active call.
final class CallIdle extends CallState {
  const CallIdle();
}

/// Preparing outbound call (checking wallet balance, permissions).
final class CallPreparing extends CallState {
  const CallPreparing(this.contact);
  final Contact contact;

  @override
  List<Object?> get props => <Object?>[contact];
}

/// Outbound RING sent, waiting for peer ANSWER (up to 30 s).
final class CallRinging extends CallState {
  const CallRinging(this.session);
  final CallSession session;

  @override
  List<Object?> get props => <Object?>[session];
}

/// Inbound RING received, presenting ringing screen to user.
final class CallIncoming extends CallState {
  const CallIncoming({required this.ring, this.callerContact});
  final IncomingRing ring;
  final Contact? callerContact;

  @override
  List<Object?> get props => <Object?>[ring, callerContact];
}

/// Handshake in progress (ANSWER sent or verified, waiting for first audio).
final class CallConnecting extends CallState {
  const CallConnecting(this.session);
  final CallSession session;

  @override
  List<Object?> get props => <Object?>[session];
}

/// Encrypted two-way call connected and audio streaming.
final class CallConnected extends CallState {
  const CallConnected({
    required this.session,
    this.isDegraded = false,
    this.metrics = const CallMetrics(),
  });

  final CallSession session;
  final bool isDegraded;
  final CallMetrics metrics;

  CallConnected copyWith({bool? isDegraded, CallMetrics? metrics}) {
    return CallConnected(
      session: session,
      isDegraded: isDegraded ?? this.isDegraded,
      metrics: metrics ?? this.metrics,
    );
  }

  @override
  List<Object?> get props => <Object?>[session, isDegraded, metrics];
}

/// Call finished or aborted.
final class CallEnded extends CallState {
  const CallEnded({required this.reason, this.failure});

  final HangupReason reason;
  final Failure? failure;

  @override
  List<Object?> get props => <Object?>[reason, failure];
}
