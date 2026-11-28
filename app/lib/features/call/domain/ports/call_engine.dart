import 'package:slotline_protocol/slotline_protocol.dart';

import '../../../../core/result/result.dart';
import '../models/call_models.dart';

/// Abstract port for the high-frequency audio engine (runs in main isolate or engine isolate).
abstract interface class CallEngine {
  /// Stream of throttled telemetry and state signals from engine to UI.
  Stream<EngineSignal> get signals;

  /// Starts the call engine pipeline (audio IO, codecs, crypto, transport).
  Future<Result<void>> start(CallParams params);

  /// Mutes or unmutes the local microphone capture.
  Future<void> setMuted({required bool muted});

  /// Stops the call engine, releases hardware resources, and emits HANGUP.
  Future<void> stop(HangupReason reason);
}
