import 'package:equatable/equatable.dart';
import '../../domain/models/broadcast_channel.dart';

/// State of the Solana Broadcast Radio feature.
final class BroadcastState extends Equatable {
  const BroadcastState({
    this.channels = const <BroadcastChannel>[],
    this.tunedChannel,
    this.isTransmitting = false,
    this.isReceivingAudio = false,
    this.activeBroadcaster,
    this.packetsReceived = 0,
    this.loading = false,
    this.error,
  });

  /// All available public and custom channels.
  final List<BroadcastChannel> channels;

  /// Currently active / tuned channel, or null if idle.
  final BroadcastChannel? tunedChannel;

  /// Whether the local user is holding PTT to transmit.
  final bool isTransmitting;

  /// Whether an incoming voice packet is currently being played.
  final bool isReceivingAudio;

  /// Solana wallet address of the active speaker.
  final String? activeBroadcaster;

  /// Total audio packets received on this channel session.
  final int packetsReceived;

  /// Whether a channel tune-in/tune-out is in progress.
  final bool loading;

  /// User-facing error message, if any.
  final String? error;

  bool get isTunedIn => tunedChannel != null;

  BroadcastState copyWith({
    List<BroadcastChannel>? channels,
    BroadcastChannel? Function()? tunedChannel,
    bool? isTransmitting,
    bool? isReceivingAudio,
    String? Function()? activeBroadcaster,
    int? packetsReceived,
    bool? loading,
    String? Function()? error,
  }) {
    return BroadcastState(
      channels: channels ?? this.channels,
      tunedChannel: tunedChannel != null ? tunedChannel() : this.tunedChannel,
      isTransmitting: isTransmitting ?? this.isTransmitting,
      isReceivingAudio: isReceivingAudio ?? this.isReceivingAudio,
      activeBroadcaster: activeBroadcaster != null
          ? activeBroadcaster()
          : this.activeBroadcaster,
      packetsReceived: packetsReceived ?? this.packetsReceived,
      loading: loading ?? this.loading,
      error: error != null ? error() : this.error,
    );
  }

  @override
  List<Object?> get props => [
    channels,
    tunedChannel,
    isTransmitting,
    isReceivingAudio,
    activeBroadcaster,
    packetsReceived,
    loading,
    error,
  ];
}
