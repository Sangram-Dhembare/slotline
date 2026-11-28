import 'dart:async';
import 'dart:typed_data';

import 'package:slotline_audio/slotline_audio.dart';
import 'package:slotline_crypto/slotline_crypto.dart';
import 'package:slotline_protocol/slotline_protocol.dart';
import 'package:slotline_solana/slotline_solana.dart';

import '../../../core/time/clock.dart';
import '../../call/data/dynamic_solana_stream_transport.dart';
import '../../wallet/domain/models/wallet_account.dart';
import '../domain/models/broadcast_channel.dart';
import '../domain/ports/broadcast_engine.dart';

/// Full implementation of [BroadcastEngine] powering public Solana radio channels.
///
/// Features:
/// - One-to-many mass public audio transmission over Solana transaction logs.
/// - AuraStream™ DSP audio playback (100 ms hardware priming burst + Catmull-Rom PLC + 3.5 kHz smoothing filter).
/// - Push-to-Talk (PTT) half-duplex and full-duplex transmission over channel PDA routing.
class SlotlineBroadcastEngine implements BroadcastEngine {
  SlotlineBroadcastEngine({
    required AudioIo audioIo,
    required OpusCodec Function() codecFactory,
    required StreamTransport transport,
    required Clock clock,
  }) : _audioIo = audioIo,
       _codecFactory = codecFactory,
       _transport = transport,
       _clock = clock;

  final AudioIo _audioIo;
  final OpusCodec Function() _codecFactory;
  final StreamTransport _transport;
  final Clock _clock;

  final StreamController<BroadcastSignal> _signalsController =
      StreamController<BroadcastSignal>.broadcast();

  BroadcastChannel? _channel;
  WalletAccount? _localAccount;
  OpusCodec? _codec;
  AdaptiveJitterBuffer? _jitterBuffer;
  AudioBatcher? _batcher;

  StreamSubscription<ParsedRelayMessage>? _transportSubscription;
  StreamSubscription<Int16List>? _captureSubscription;
  StreamSubscription<AudioBatch>? _batcherSubscription;
  Timer? _playoutTimer;
  Timer? _silenceTimer;

  bool _active = false;
  bool _isTransmitting = false;
  bool _playoutPrimed = false;
  int _consecutivePlcTicks = 0;
  int _sendSeq = 0;

  @override
  Stream<BroadcastSignal> get signals => _signalsController.stream;

  @override
  bool get isTransmitting => _isTransmitting;

  @override
  bool get isTunedIn => _active && _channel != null;

  @override
  BroadcastChannel? get currentChannel => _channel;

  @override
  Future<void> tuneIn({
    required BroadcastChannel channel,
    required WalletAccount localAccount,
  }) async {
    await leave();

    _channel = channel;
    _localAccount = localAccount;
    _active = true;
    _playoutPrimed = false;
    _consecutivePlcTicks = 0;
    _sendSeq = 0;

    _jitterBuffer = AdaptiveJitterBuffer(
      framesPerBatch: AudioConstants.defaultFramesPerBatch,
    );

    _codec = _codecFactory();
    _batcher = AudioBatcher(
      codec: _codec!,
      framesPerBatch: AudioConstants.defaultFramesPerBatch,
      enableRedundancy: true,
    );

    try {
      await _audioIo.start();
    } catch (_) {
      // Audio IO capture failure (e.g. mic permission) must not block listening
    }

    if (_transport is DynamicSolanaStreamTransport) {
      (_transport as DynamicSolanaStreamTransport).setActiveAccount(localAccount);
    }

    // Subscribe to the channel's Solana routing address
    _transportSubscription = _transport
        .subscribe(channel.routingAddress)
        .listen(_handleInboundMessage);

    // Playout clock: 20 ms ticks fed to AuraStream™ DSP engine
    _playoutTimer = Timer.periodic(const Duration(milliseconds: 20), (_) {
      _tickPlayout();
    });
  }

  @override
  Future<void> setTransmitting(bool transmitting) async {
    if (!_active || _isTransmitting == transmitting) return;
    _isTransmitting = transmitting;
    _signalsController.add(BroadcastTransmittingChangedSignal(transmitting));

    if (transmitting) {
      try {
        await _audioIo.start();
      } catch (_) {}
      _startMicCapture();
    } else {
      await _stopMicCapture();
    }
  }

  void _startMicCapture() {
    _captureSubscription?.cancel();
    _batcherSubscription?.cancel();

    _captureSubscription = _audioIo.captureFrames.listen((Int16List pcm) {
      if (!_active || !_isTransmitting) return;
      try {
        _batcher?.addFrame(pcm);
      } catch (_) {}
    });

    _batcherSubscription = _batcher?.batches.listen((AudioBatch batch) async {
      if (!_active || !_isTransmitting || _channel == null) return;

      try {
        final seq = _sendSeq++;
        final payload = batch.encode();

        final audioInstruction = AudioInstruction(
          callId: _channel!.id,
          seq: seq,
          sealed: payload,
        );

        _batcher?.notifySendStarted();
        try {
          await _transport.publish(
            audioInstruction,
            mentionAddress: _channel!.routingAddress,
            skipPreflight: true,
            maxRetries: 0,
          );
        } finally {
          _batcher?.notifySendFinished();
        }
      } catch (_) {}
    });
  }

  Future<void> _stopMicCapture() async {
    await _captureSubscription?.cancel();
    _captureSubscription = null;
    await _batcherSubscription?.cancel();
    _batcherSubscription = null;
  }

  void _handleInboundMessage(ParsedRelayMessage message) {
    if (!_active || _channel == null || message is! ParsedAudioMessage) return;

    // Verify message belongs to this radio channel
    if (!constantTimeEquals(message.callId, _channel!.id)) return;

    // Drop self-echo if local user is currently transmitting
    if (_localAccount != null &&
        constantTimeEquals(message.signer, _localAccount!.walletPubkey)) {
      return;
    }

    try {
      final broadcaster = Base58.encode(message.signer);
      _signalsController.add(
        BroadcastAudioReceivingSignal(
          broadcasterAddress: broadcaster,
          seq: message.seq,
        ),
      );

      // Reset silence watchdog timer
      _silenceTimer?.cancel();
      _silenceTimer = Timer(const Duration(milliseconds: 600), () {
        if (_active) {
          _signalsController.add(const BroadcastAudioEndedSignal());
        }
      });

      // Decode public broadcast audio batch
      final batch = AudioBatch.decode(message.sealed);
      final frames = batch.frames.map((AudioFrame f) => f.opusPacket).toList();

      _jitterBuffer?.push(
        message.seq,
        frames,
        arrivedAtMs: _clock.nowMilliseconds(),
        redundant: batch.isRedundant,
      );
    } catch (_) {}
  }

  void _tickPlayout() {
    if (!_active || _jitterBuffer == null || _codec == null) return;

    try {
      // AuraStream™ 100 ms Hardware Priming Burst
      if (!_playoutPrimed) {
        final Uint8List? firstFrame = _jitterBuffer!.popFrame();
        if (firstFrame == null) return;

        final List<int> primedPcm = <int>[];
        primedPcm.addAll(_codec!.decode(firstFrame));

        for (int i = 0; i < 4; i++) {
          final Uint8List? nextFrame = _jitterBuffer!.popFrame();
          if (nextFrame != null) {
            primedPcm.addAll(_codec!.decode(nextFrame));
          }
        }

        _playoutPrimed = true;
        _audioIo.playFrame(Int16List.fromList(primedPcm));
        return;
      }

      final Uint8List? frame = _jitterBuffer!.popFrame();
      if (frame == null) {
        if (_consecutivePlcTicks < 8) {
          // AuraStream™ Catmull-Rom Cubic Spline PLC + 3.5 kHz smoothing filter
          _consecutivePlcTicks++;
          final Int16List plc = _codec!.decode(null);
          _audioIo.playFrame(plc);
          return;
        }
        _consecutivePlcTicks = 0;
        _playoutPrimed = false;
        return;
      }

      _consecutivePlcTicks = 0;
      final Int16List pcm = _codec!.decode(frame);
      _audioIo.playFrame(pcm);
    } catch (_) {}
  }

  @override
  Future<void> leave() async {
    _active = false;
    _isTransmitting = false;
    _playoutPrimed = false;

    _playoutTimer?.cancel();
    _playoutTimer = null;
    _silenceTimer?.cancel();
    _silenceTimer = null;

    await _stopMicCapture();
    await _transportSubscription?.cancel();
    _transportSubscription = null;

    _jitterBuffer = null;

    _codec?.dispose();
    _codec = null;
    await _batcher?.dispose();
    _batcher = null;

    _channel = null;
  }

  @override
  void dispose() {
    leave();
    _signalsController.close();
  }
}
