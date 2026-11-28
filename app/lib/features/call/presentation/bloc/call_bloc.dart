import 'dart:async';
import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:slotline_crypto/slotline_crypto.dart';
import 'package:slotline_protocol/slotline_protocol.dart';

import '../../../../core/failure/failure.dart';
import '../../../../core/result/result.dart';
import '../../../contacts/domain/models/contact.dart';
import '../../../contacts/domain/repositories/contacts_repository.dart';
import '../../../wallet/domain/models/wallet_account.dart';
import '../../../wallet/domain/repositories/wallet_repository.dart';
import '../../domain/models/call_models.dart';
import '../../domain/ports/call_engine.dart';
import '../../domain/ports/incoming_calls.dart';
import 'call_event.dart';
import 'call_state.dart';

/// BLoC orchestrating the call lifecycle state machine according to FLUTTER_APP.md 7.1.
class CallBloc extends Bloc<CallEvent, CallState> {
  CallBloc({
    required CallEngine callEngine,
    required IncomingCalls incomingCalls,
    required WalletRepository walletRepository,
    required ContactsRepository contactsRepository,
  }) : _callEngine = callEngine,
       _incomingCalls = incomingCalls,
       _walletRepository = walletRepository,
       _contactsRepository = contactsRepository,
       super(const CallIdle()) {
    on<CallRequested>(_onCallRequested, transformer: sequential());
    on<RingReceived>(_onRingReceived, transformer: sequential());
    on<CallAccepted>(_onCallAccepted, transformer: sequential());
    on<CallDeclined>(_onCallDeclined, transformer: sequential());
    on<AnswerReceived>(_onAnswerReceived, transformer: sequential());
    on<HangupRequested>(_onHangupRequested, transformer: sequential());
    on<HangupReceived>(_onHangupReceived, transformer: sequential());
    on<EngineSignalReceived>(
      _onEngineSignalReceived,
      transformer: sequential(),
    );
    on<TimeoutElapsed>(_onTimeoutElapsed, transformer: sequential());
    on<Reset>(_onReset, transformer: sequential());

    _signalsSubscription = _callEngine.signals.listen((EngineSignal signal) {
      add(EngineSignalReceived(signal));
    });

    _ringsSubscription = _incomingCalls.rings.listen((IncomingRing ring) {
      add(RingReceived(ring));
    });
  }

  final CallEngine _callEngine;
  final IncomingCalls _incomingCalls;
  final WalletRepository _walletRepository;
  final ContactsRepository _contactsRepository;

  StreamSubscription<EngineSignal>? _signalsSubscription;
  StreamSubscription<IncomingRing>? _ringsSubscription;
  Timer? _activeTimer;

  static const int minBalanceLamports = 15000;

  void _startTimer(Duration duration, CallTimeoutKind kind) {
    _activeTimer?.cancel();
    _activeTimer = Timer(duration, () => add(TimeoutElapsed(kind)));
  }

  void _cancelTimer() {
    _activeTimer?.cancel();
    _activeTimer = null;
  }

  Future<void> _onCallRequested(
    CallRequested event,
    Emitter<CallState> emit,
  ) async {
    if (state is! CallIdle) return;

    emit(CallPreparing(event.contact));

    // Guard: check wallet balance, auto-request airdrop on dev/local if low
    final Result<int> balResult = await _walletRepository.balance();
    if (balResult.isOk && balResult.unwrap() < minBalanceLamports) {
      await _walletRepository.requestAirdrop(1000000000); // 1 SOL
      await Future<void>.delayed(const Duration(milliseconds: 500));
    } else if (balResult.isErr) {
      await _walletRepository.requestAirdrop(1000000000);
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }

    final Result<WalletAccount> accountResult = await _walletRepository
        .loadOrCreate();
    if (accountResult.isErr) {
      emit(
        const CallEnded(
          reason: HangupReason.normal,
          failure: CryptoFailure('wallet_load_failed'),
        ),
      );
      return;
    }

    final WalletAccount account = accountResult.unwrap();
    final int suite = event.contact.card.kemFlags == 1
        ? suiteX25519MlKem512
        : suiteX25519;
    final session = CallSession(
      callId: generateCallId(),
      peer: event.contact,
      isCaller: true,
      startedAt: DateTime.now(),
      suite: suite,
    );

    final startResult = await _callEngine.start(
      CallParams(session: session, localAccount: account),
    );

    if (startResult.isErr) {
      emit(
        const CallEnded(
          reason: HangupReason.normal,
          failure: NetworkFailure('engine_start_failed'),
        ),
      );
      return;
    }

    emit(CallRinging(session));
    _startTimer(const Duration(seconds: 30), CallTimeoutKind.ringTimeout);
  }

  Future<void> _onRingReceived(
    RingReceived event,
    Emitter<CallState> emit,
  ) async {
    if (state is CallIncoming) {
      final current = state as CallIncoming;
      if (listEquals(current.ring.callId, event.ring.callId)) {
        // Duplicate ring notification for active incoming call - ignore
        return;
      }
    }

    if (state is! CallIdle && state is! CallEnded) {
      // Busy: already on an active call. Return HANGUP reason 2 (busy).
      await _callEngine.stop(HangupReason.busy);
      return;
    }

    emit(CallIncoming(ring: event.ring));
  }

  Future<void> _onCallAccepted(
    CallAccepted event,
    Emitter<CallState> emit,
  ) async {
    final currentState = state;
    if (currentState is! CallIncoming) return;

    // Check balance; auto-request airdrop if low on dev/local
    final Result<int> balResult = await _walletRepository.balance();
    if (balResult.isOk && balResult.unwrap() < minBalanceLamports) {
      await _walletRepository.requestAirdrop(1000000000); // 1 SOL
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }

    final Result<WalletAccount> accountResult = await _walletRepository
        .loadOrCreate();
    if (accountResult.isErr) {
      emit(
        const CallEnded(
          reason: HangupReason.normal,
          failure: CryptoFailure('wallet_load_failed'),
        ),
      );
      return;
    }

    final WalletAccount account = accountResult.unwrap();
    final placeholderPeer = Contact(
      id: currentState.ring.callerWalletAddress,
      name: 'Peer ${currentState.ring.callerWalletAddress.substring(0, 6)}...',
      card: ContactCard(
        version: protoVersion,
        wallet: currentState.ring.callerPubkey,
        x25519StaticPk: currentState.ring.ringBody.ephX25519,
        kemFlags: 0,
        sig: currentState.ring.ringBody.bindingSig,
      ),
      fingerprint: '',
      addedAt: DateTime.now(),
    );

    final List<Contact> allContacts = await _contactsRepository.watch().first;
    Contact peer = placeholderPeer;
    for (final Contact c in allContacts) {
      if (c.id == currentState.ring.callerWalletAddress) {
        peer = c;
        break;
      }
    }

    final session = CallSession(
      callId: currentState.ring.callId,
      peer: peer,
      isCaller: false,
      startedAt: DateTime.now(),
      suite: currentState.ring.ringBody.suite,
      ringBody: currentState.ring.ringBody,
    );

    final startResult = await _callEngine.start(
      CallParams(session: session, localAccount: account),
    );

    if (startResult.isErr) {
      emit(
        const CallEnded(
          reason: HangupReason.normal,
          failure: NetworkFailure('engine_start_failed'),
        ),
      );
      return;
    }

    _cancelTimer();
    emit(CallConnected(session: session));
  }

  Future<void> _onCallDeclined(
    CallDeclined event,
    Emitter<CallState> emit,
  ) async {
    if (state is! CallIncoming) return;
    await _callEngine.stop(HangupReason.rejected);
    emit(const CallEnded(reason: HangupReason.rejected));
  }

  Future<void> _onAnswerReceived(
    AnswerReceived event,
    Emitter<CallState> emit,
  ) async {
    final currentState = state;
    if (currentState is! CallRinging) return;

    _cancelTimer();
    emit(CallConnecting(currentState.session));
    _startTimer(const Duration(seconds: 30), CallTimeoutKind.handshakeTimeout);
  }

  Future<void> _onHangupRequested(
    HangupRequested event,
    Emitter<CallState> emit,
  ) async {
    _cancelTimer();
    await _callEngine.stop(HangupReason.normal);
    emit(const CallEnded(reason: HangupReason.normal));
  }

  Future<void> _onHangupReceived(
    HangupReceived event,
    Emitter<CallState> emit,
  ) async {
    _cancelTimer();
    await _callEngine.stop(event.reason);
    emit(CallEnded(reason: event.reason));
  }

  Future<void> _onEngineSignalReceived(
    EngineSignalReceived event,
    Emitter<CallState> emit,
  ) async {
    final signal = event.signal;
    final currentState = state;

    if (signal is FirstAudioReceivedSignal) {
      if (currentState is CallConnecting) {
        _cancelTimer();
        emit(CallConnected(session: currentState.session));
      } else if (currentState is CallRinging) {
        _cancelTimer();
        emit(CallConnected(session: currentState.session));
      }
    } else if (signal is AnswerReceivedSignal) {
      if (currentState is CallRinging) {
        _cancelTimer();
        emit(CallConnected(session: currentState.session));
      } else if (currentState is CallConnecting) {
        _cancelTimer();
        emit(CallConnected(session: currentState.session));
      }
    } else if (signal is RemoteHangupSignal) {
      _cancelTimer();
      await _callEngine.stop(signal.reason);
      emit(CallEnded(reason: signal.reason));
    } else if (signal is MetricsSignal) {
      if (currentState is CallConnected) {
        emit(currentState.copyWith(metrics: signal.metrics));
      }
    } else if (signal is ConnectionLostSignal) {
      if (currentState is CallConnected) {
        emit(currentState.copyWith(isDegraded: true));
      }
    } else if (signal is FatalSignal) {
      _cancelTimer();
      emit(
        CallEnded(
          reason: HangupReason.error,
          failure: ProtocolFailure(signal.failureCode),
        ),
      );
    }
  }

  Future<void> _onTimeoutElapsed(
    TimeoutElapsed event,
    Emitter<CallState> emit,
  ) async {
    await _callEngine.stop(HangupReason.timeout);
    emit(const CallEnded(reason: HangupReason.timeout));
  }

  void _onReset(Reset event, Emitter<CallState> emit) {
    if (state is CallEnded) {
      emit(const CallIdle());
    }
  }

  @override
  Future<void> close() async {
    _cancelTimer();
    await _signalsSubscription?.cancel();
    await _ringsSubscription?.cancel();
    return super.close();
  }
}
