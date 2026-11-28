import 'dart:typed_data';

import 'package:equatable/equatable.dart';
import 'package:slotline_protocol/slotline_protocol.dart';

import '../../../contacts/domain/models/contact.dart';
import '../../../wallet/domain/models/wallet_account.dart';

/// Call session descriptor for an active or transitioning call.
final class CallSession extends Equatable {
  const CallSession({
    required this.callId,
    required this.peer,
    required this.isCaller,
    required this.startedAt,
    this.suite = suiteX25519,
    this.ringBody,
  });

  /// 8-byte random Call ID (CSPRNG).
  final Uint8List callId;

  /// Remote peer contact details.
  final Contact peer;

  /// Whether the local user is the initiator (caller).
  final bool isCaller;

  /// Timestamp when the session transitioned to connecting.
  final DateTime startedAt;

  /// Cryptographic suite: 1 (X25519), 2 (hybrid ML-KEM-512), 3 (ML-KEM-768).
  final int suite;

  /// Inbound RING body when acting as callee.
  final RingBody? ringBody;

  @override
  List<Object?> get props => <Object?>[
    callId,
    peer,
    isCaller,
    startedAt,
    suite,
    ringBody,
  ];
}

/// Parameters passed to start the call engine.
final class CallParams extends Equatable {
  const CallParams({
    required this.session,
    required this.localAccount,
    this.initialMuted = true,
  });

  final CallSession session;
  final WalletAccount localAccount;
  final bool initialMuted;

  @override
  List<Object?> get props => <Object?>[session, localAccount, initialMuted];
}

/// Real-time connection and telemetry metrics (throttled to <= 4 Hz).
final class CallMetrics extends Equatable {
  const CallMetrics({
    this.batchesSent = 0,
    this.batchesReceived = 0,
    this.duplicates = 0,
    this.lostBatches = 0,
    this.outOfOrderBatches = 0,
    this.chainDelayP50Ms = 0,
    this.chainDelayP95Ms = 0,
    this.jitterDepthMs = 0,
    this.underruns = 0,
    this.aeadFailures = 0,
    this.reconnects = 0,
    this.inFlightSends = 0,
    this.droppedBatches = 0,
    this.estimatedCostLamports = 0,
  });

  final int batchesSent;
  final int batchesReceived;
  final int duplicates;
  final int lostBatches;
  final int outOfOrderBatches;
  final int chainDelayP50Ms;
  final int chainDelayP95Ms;
  final int jitterDepthMs;
  final int underruns;
  final int aeadFailures;
  final int reconnects;
  final int inFlightSends;
  final int droppedBatches;
  final int estimatedCostLamports;

  @override
  List<Object?> get props => <Object?>[
    batchesSent,
    batchesReceived,
    duplicates,
    lostBatches,
    outOfOrderBatches,
    chainDelayP50Ms,
    chainDelayP95Ms,
    jitterDepthMs,
    underruns,
    aeadFailures,
    reconnects,
    inFlightSends,
    droppedBatches,
    estimatedCostLamports,
  ];
}

/// Sealed telemetry signals emitted from the call engine isolate/service to UI.
sealed class EngineSignal extends Equatable {
  const EngineSignal();

  @override
  List<Object?> get props => <Object?>[];
}

/// Metrics update throttled to <= 4 Hz.
final class MetricsSignal extends EngineSignal {
  const MetricsSignal(this.metrics);
  final CallMetrics metrics;

  @override
  List<Object?> get props => <Object?>[metrics];
}

/// First audio batch received and decrypted successfully.
final class FirstAudioReceivedSignal extends EngineSignal {
  const FirstAudioReceivedSignal();
}

/// Remote peer accepted the call and sent an ANSWER message.
final class AnswerReceivedSignal extends EngineSignal {
  const AnswerReceivedSignal();
}

/// Remote peer ended the call with a HANGUP message.
final class RemoteHangupSignal extends EngineSignal {
  const RemoteHangupSignal(this.reason);
  final HangupReason reason;

  @override
  List<Object?> get props => <Object?>[reason];
}

/// Prolonged silence detected exceeding warn threshold.
final class ConnectionLostSignal extends EngineSignal {
  const ConnectionLostSignal();
}

/// Unrecoverable engine error.
final class FatalSignal extends EngineSignal {
  const FatalSignal(this.failureCode);
  final String failureCode;

  @override
  List<Object?> get props => <Object?>[failureCode];
}

/// Notification of an incoming RING message.
final class IncomingRing extends Equatable {
  const IncomingRing({
    required this.callId,
    required this.callerWalletAddress,
    required this.callerPubkey,
    required this.ringBody,
    required this.receivedAt,
  });

  final Uint8List callId;
  final String callerWalletAddress;
  final Uint8List callerPubkey;
  final RingBody ringBody;
  final DateTime receivedAt;

  @override
  List<Object?> get props => <Object?>[
    callId,
    callerWalletAddress,
    callerPubkey,
    ringBody,
    receivedAt,
  ];
}

/// Kinds of timers managed by CallBloc.
enum CallTimeoutKind {
  ringTimeout, // 30 s
  handshakeTimeout, // 5 s
  silenceWarnTimeout, // 5 s
  silenceEndTimeout, // 20 s
}
