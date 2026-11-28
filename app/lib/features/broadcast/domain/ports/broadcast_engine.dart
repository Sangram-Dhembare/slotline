import 'dart:typed_data';
import 'package:equatable/equatable.dart';
import '../../../wallet/domain/models/wallet_account.dart';
import '../models/broadcast_channel.dart';

/// Sealed telemetry and audio event signals emitted by the broadcast engine.
sealed class BroadcastSignal extends Equatable {
  const BroadcastSignal();

  @override
  List<Object?> get props => [];
}

/// Signal emitted when voice audio is actively arriving on the tuned channel.
final class BroadcastAudioReceivingSignal extends BroadcastSignal {
  const BroadcastAudioReceivingSignal({
    required this.broadcasterAddress,
    required this.seq,
  });

  final String broadcasterAddress;
  final int seq;

  @override
  List<Object?> get props => [broadcasterAddress, seq];
}

/// Signal emitted when an active audio stream on the channel finishes or pauses.
final class BroadcastAudioEndedSignal extends BroadcastSignal {
  const BroadcastAudioEndedSignal();
}

/// Signal emitted when local transmission state transitions (PTT start/stop).
final class BroadcastTransmittingChangedSignal extends BroadcastSignal {
  const BroadcastTransmittingChangedSignal(this.isTransmitting);

  final bool isTransmitting;

  @override
  List<Object?> get props => [isTransmitting];
}

/// Port interface for tuning into and broadcasting on public Solana radio channels.
abstract interface class BroadcastEngine {
  /// Reactive stream of audio reception and transmission events.
  Stream<BroadcastSignal> get signals;

  /// Tunes into a broadcast channel and subscribes to its Solana routing address.
  Future<void> tuneIn({
    required BroadcastChannel channel,
    required WalletAccount localAccount,
  });

  /// Leaves the active channel and releases audio playback and network subscriptions.
  Future<void> leave();

  /// Starts or stops transmitting local microphone audio to the channel.
  Future<void> setTransmitting(bool transmitting);

  /// Whether the local user is currently actively transmitting voice audio.
  bool get isTransmitting;

  /// Whether the engine is currently tuned into an active channel.
  bool get isTunedIn;

  /// The currently tuned channel, or `null` if idle.
  BroadcastChannel? get currentChannel;

  /// Disposes resources and terminates active streams.
  void dispose();
}
