import 'dart:async';
import 'dart:convert';

import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../core/storage/secure_storage.dart';
import '../../../wallet/domain/repositories/wallet_repository.dart';
import '../../domain/models/broadcast_channel.dart';
import '../../domain/ports/broadcast_engine.dart';
import 'broadcast_state.dart';

/// Cubit managing state for public Solana broadcast radio channels.
class BroadcastCubit extends Cubit<BroadcastState> {
  BroadcastCubit({
    required BroadcastEngine engine,
    required WalletRepository walletRepository,
    required SecureStorage secureStorage,
  }) : _engine = engine,
       _walletRepository = walletRepository,
       _secureStorage = secureStorage,
       super(const BroadcastState()) {
    _signalsSubscription = _engine.signals.listen(_handleSignal);
    loadChannels();
  }

  final BroadcastEngine _engine;
  final WalletRepository _walletRepository;
  final SecureStorage _secureStorage;

  StreamSubscription<BroadcastSignal>? _signalsSubscription;
  static const String _customChannelsKey = 'slotline_custom_broadcast_channels';

  void _handleSignal(BroadcastSignal signal) {
    switch (signal) {
      case BroadcastAudioReceivingSignal s:
        emit(
          state.copyWith(
            isReceivingAudio: true,
            activeBroadcaster: () => s.broadcasterAddress,
            packetsReceived: state.packetsReceived + 1,
          ),
        );
      case BroadcastAudioEndedSignal _:
        emit(
          state.copyWith(
            isReceivingAudio: false,
            activeBroadcaster: () => null,
          ),
        );
      case BroadcastTransmittingChangedSignal s:
        emit(state.copyWith(isTransmitting: s.isTransmitting));
    }
  }

  Future<void> loadChannels() async {
    final List<BroadcastChannel> channels = List<BroadcastChannel>.from(
      BroadcastChannel.defaultChannels,
    );

    try {
      final String? raw = await _secureStorage.read(_customChannelsKey);
      if (raw != null && raw.isNotEmpty) {
        final List<dynamic> list = jsonDecode(raw) as List<dynamic>;
        for (final item in list) {
          channels.add(BroadcastChannel.fromJson(item as Map<String, dynamic>));
        }
      }
    } catch (_) {}

    emit(state.copyWith(channels: channels));
  }

  Future<void> tuneIn(BroadcastChannel channel) async {
    emit(
      state.copyWith(
        loading: true,
        tunedChannel: () => channel,
        error: () => null,
      ),
    );

    final accountResult = await _walletRepository.loadOrCreate();
    if (accountResult.isErr) {
      emit(
        state.copyWith(
          loading: false,
          error: () => 'Failed to load wallet account',
        ),
      );
      return;
    }

    try {
      await _engine.tuneIn(
        channel: channel,
        localAccount: accountResult.unwrap(),
      );

      emit(
        state.copyWith(
          loading: false,
          tunedChannel: () => channel,
          packetsReceived: 0,
          isReceivingAudio: false,
          activeBroadcaster: () => null,
        ),
      );
    } catch (e) {
      emit(
        state.copyWith(
          loading: false,
          error: () => 'Failed to tune into channel: $e',
        ),
      );
    }
  }

  Future<void> leaveChannel() async {
    await _engine.leave();
    emit(
      state.copyWith(
        tunedChannel: () => null,
        isTransmitting: false,
        isReceivingAudio: false,
        activeBroadcaster: () => null,
      ),
    );
  }

  Future<void> startTransmitting() async {
    if (!state.isTunedIn) return;
    await _engine.setTransmitting(true);
  }

  Future<void> stopTransmitting() async {
    await _engine.setTransmitting(false);
  }

  Future<void> createChannel({
    required String name,
    required String description,
  }) async {
    final cleanName = name.trim();
    if (cleanName.isEmpty) return;

    final id = BroadcastChannel.deriveIdFromName(cleanName);
    final freqInt = (id[0] % 20) + 88;
    final freqDec = id[1] % 10;
    final freqLabel = 'CH-CUST • $freqInt.$freqDec MHz';

    final channel = BroadcastChannel(
      id: id,
      name: cleanName,
      description: description.trim().isNotEmpty
          ? description.trim()
          : 'Custom community broadcast channel on Solana.',
      frequencyLabel: freqLabel,
      isPreset: false,
    );

    final currentCustom = <BroadcastChannel>[];
    for (final c in state.channels) {
      if (!c.isPreset) {
        currentCustom.add(c);
      }
    }
    currentCustom.add(channel);

    await _secureStorage.write(
      _customChannelsKey,
      jsonEncode(currentCustom.map((c) => c.toJson()).toList()),
    );

    await loadChannels();
  }

  @override
  Future<void> close() {
    _signalsSubscription?.cancel();
    _engine.dispose();
    return super.close();
  }
}
