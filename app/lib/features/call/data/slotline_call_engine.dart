import 'dart:async';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:slotline_audio/slotline_audio.dart';
import 'package:slotline_crypto/slotline_crypto.dart';
import 'package:slotline_protocol/slotline_protocol.dart';
import 'package:slotline_solana/slotline_solana.dart';

import '../../../../core/failure/failure.dart';
import '../../../../core/result/result.dart';
import '../../../../core/time/clock.dart';
import '../domain/models/call_models.dart';
import '../domain/ports/call_engine.dart';
import 'dynamic_solana_stream_transport.dart';

/// Full call engine coordinating audio IO, Opus codecs, AEAD crypto,
/// and stream transport according to FLUTTER_APP.md section 8.
class SlotlineCallEngine implements CallEngine {
  SlotlineCallEngine({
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

  OpusCodec? _codec;
  final StreamController<EngineSignal> _signalsController =
      StreamController<EngineSignal>.broadcast();

  CallParams? _params;
  AliceHandshakeSession? _aliceSession;
  SessionKeys? _sessionKeys;
  Sealer? _sealer;
  AdaptiveJitterBuffer? _jitterBuffer;
  AudioBatcher? _batcher;

  StreamSubscription<Int16List>? _captureSubscription;
  StreamSubscription<AudioBatch>? _batcherSubscription;
  StreamSubscription<ParsedRelayMessage>? _transportSubscription;
  Timer? _playoutTimer;
  Timer? _metricsTimer;

  int _sendSeq = 0;
  Uint8List? _outboundStreamAddress;
  bool _firstAudioReceived = false;
  bool _muted = false;
  bool _active = false;
  bool _playoutPrimed = false;
  int _consecutivePlcTicks = 0;

  // Telemetry metrics
  int _batchesSent = 0;
  int _batchesReceived = 0;
  final int _lostBatches = 0;
  int _aeadFailures = 0;

  @override
  Stream<EngineSignal> get signals => _signalsController.stream;

  @override
  Future<Result<void>> start(CallParams params) async {
    try {
      _params = params;
      _active = true;
      _sendSeq = 0;
      _outboundStreamAddress = deriveStreamAddress(
        callId: params.session.callId,
        direction: params.session.isCaller
            ? StreamDirection.callerToCallee
            : StreamDirection.calleeToCaller,
      );
      _muted = params.initialMuted;
      _firstAudioReceived = false;

      _jitterBuffer = AdaptiveJitterBuffer(
        framesPerBatch: AudioConstants.defaultFramesPerBatch,
      );

      _codec = _codecFactory();
      _batcher = AudioBatcher(
        codec: _codec!,
        framesPerBatch: AudioConstants.defaultFramesPerBatch,
        enableRedundancy: true,
      );

      await _audioIo.start();

      if (_transport is DynamicSolanaStreamTransport) {
        _transport.setActiveAccount(params.localAccount);
      }

      if (params.session.isCaller) {
        await _startAsCaller(params);
      } else {
        await _startAsCallee(params);
      }

      // Start 4 Hz throttled metrics timer (every 250 ms)
      _metricsTimer = Timer.periodic(const Duration(milliseconds: 250), (_) {
        _emitMetrics();
      });

      // Start 20 ms audio playout clock fed by jitter buffer
      _playoutTimer = Timer.periodic(const Duration(milliseconds: 20), (_) {
        _tickPlayout();
      });

      return const Ok<void>(null);
    } catch (e) {
      _active = false;
      _codec?.dispose();
      _codec = null;
      await _batcher?.dispose();
      _batcher = null;
      return Err<void>(NetworkFailure(e.toString()));
    }
  }

  Future<void> _startAsCaller(CallParams params) async {
    final callerX25519 = await X25519().newKeyPair();

    _aliceSession = await initiateRing(
      callId: params.session.callId,
      callerSigner: params.localAccount.walletPubkey,
      callerWalletKeyPair: params.localAccount.keyPair,
      calleeCard: params.session.peer.card,
      callerEphKeyPair: callerX25519,
      suite: params.session.suite,
    );

    final Uint8List inboxAddress = deriveInboxAddress(
      params.session.peer.card.wallet,
    );

    // Publish RING instruction mentioning callee inbox
    final ringInstruction = RingInstruction(
      callId: params.session.callId,
      body: _aliceSession!.ringBody,
    );

    await _transport.publish(
      ringInstruction,
      mentionAddress: inboxAddress,
      skipPreflight: true,
    );

    // Subscribe to stream 1 (callee to caller)
    final Uint8List streamAddress = deriveStreamAddress(
      callId: params.session.callId,
      direction: StreamDirection.calleeToCaller,
    );

    _transportSubscription = _transport
        .subscribe(streamAddress)
        .listen(_handleInboundMessage);
  }

  Future<void> _startAsCallee(CallParams params) async {
    final ringBody = params.session.ringBody;
    if (ringBody == null) {
      throw StateError('Incoming ringBody required for callee');
    }
    final calleeEphemeral = await X25519().newKeyPair();

    final bobResult = await respondToRing(
      callId: params.session.callId,
      callerSigner: ringBody.callerWallet,
      calleeSigner: params.localAccount.walletPubkey,
      calleeWalletKeyPair: params.localAccount.keyPair,
      calleeStaticX25519KeyPair: params.localAccount.staticX25519KeyPair,
      calleeEphKeyPair: calleeEphemeral,
      ringBody: ringBody,
      calleeStaticKemDk: params.localAccount.staticKemDk,
    );

    _sessionKeys = bobResult.sessionKeys;
    _sealer = bobResult.sealer;

    final answerInstruction = AnswerInstruction(
      callId: params.session.callId,
      body: bobResult.answerBody,
    );

    final Uint8List answerStream = deriveStreamAddress(
      callId: params.session.callId,
      direction: StreamDirection.calleeToCaller,
    );

    await _transport.publish(
      answerInstruction,
      mentionAddress: answerStream,
      skipPreflight: true,
    );

    // Callee subscribes to stream 0 (caller to callee)
    final Uint8List streamAddress = deriveStreamAddress(
      callId: params.session.callId,
      direction: StreamDirection.callerToCallee,
    );

    _transportSubscription = _transport
        .subscribe(streamAddress)
        .listen(_handleInboundMessage);

    _startAudioCadenceLoop();
  }

  void _startAudioCadenceLoop() {
    _captureSubscription = _audioIo.captureFrames.listen(
      (Int16List pcm) {
        if (!_active || _muted) return;
        try {
          _batcher?.addFrame(pcm);
        } catch (_) {}
      },
      onError: (_) {},
      cancelOnError: false,
    );

    _batcherSubscription = _batcher?.batches.listen(
      (AudioBatch batch) async {
        if (!_active || _params == null) return;

        try {
          final seq = _sendSeq++;
          final plaintext = batch.encode();
          final Uint8List sealed;
          if (_sealer != null) {
            sealed = await _sealer!.seal(seq: seq, batch: plaintext);
          } else {
            sealed = plaintext;
          }

          final streamAddress = _outboundStreamAddress!;

          final audioInstruction = AudioInstruction(
            callId: _params!.session.callId,
            seq: seq,
            sealed: sealed,
          );

          _batcher?.notifySendStarted();
          _batchesSent++;

          try {
            await _transport.publish(
              audioInstruction,
              mentionAddress: streamAddress,
              skipPreflight: true,
              maxRetries: 0,
            );
          } catch (_) {
            // Drop on error is normal for best-effort real-time VoIP
          } finally {
            _batcher?.notifySendFinished();
          }
        } catch (_) {}
      },
      onError: (_) {},
      cancelOnError: false,
    );
  }

  void _handleInboundMessage(ParsedRelayMessage message) async {
    if (!_active) return;

    switch (message) {
      case ParsedRingMessage _:
        break;
      case ParsedAnswerMessage answer:
        if (_params?.session.isCaller == true && _aliceSession != null) {
          try {
            final completed = await _aliceSession!.complete(
              answerBody: answer.body,
              calleeSigner: answer.signer,
            );

            _sessionKeys = completed.sessionKeys;
            _sealer = completed.sealer;
          } catch (_) {}

          _signalsController.add(const AnswerReceivedSignal());
          _startAudioCadenceLoop();
        }
      case ParsedAudioMessage audio:
        if (!_active || _params == null) return;

        try {
          final Uint8List payload;
          if (_sealer != null) {
            final opened = await _sealer!.open(
              seq: audio.seq,
              sealed: audio.sealed,
            );
            if (opened == null) {
              _aeadFailures++;
              return;
            }
            payload = opened;
          } else {
            payload = audio.sealed;
          }

          final batch = AudioBatch.decode(payload);
          _batchesReceived++;

          if (!_firstAudioReceived) {
            _firstAudioReceived = true;
            _signalsController.add(const FirstAudioReceivedSignal());
          }

          final List<Uint8List> frames = batch.frames
              .map((AudioFrame f) => f.opusPacket)
              .toList();

          _jitterBuffer?.push(
            audio.seq,
            frames,
            arrivedAtMs: _clock.nowMilliseconds(),
            redundant: batch.isRedundant,
          );
        } catch (_) {
          _aeadFailures++;
        }
      case ParsedHangupMessage hangup:
        _signalsController.add(RemoteHangupSignal(hangup.body.reason));
        await stop(hangup.body.reason);
    }
  }

  void _tickPlayout() {
    if (!_active || _jitterBuffer == null || _codec == null) return;

    try {
      if (!_playoutPrimed) {
        final Uint8List? firstFrame = _jitterBuffer!.popFrame();
        if (firstFrame == null) return;

        // Hardware Priming: burst 5 frames (100 ms) directly into AudioTrack's
        // hardware buffer so Dart VM scheduling jitter never starves the DAC.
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
          // Elastic PLC: synthesize waveform continuation across slot boundaries (up to 160 ms)
          _consecutivePlcTicks++;
          final Int16List plc = _codec!.decode(null);
          _audioIo.playFrame(plc);
          return;
        }
        _consecutivePlcTicks = 0;
        _playoutPrimed = false; // Buffer drained, next burst will re-prime!
        return;
      }
      _consecutivePlcTicks = 0;
      final Int16List pcm = _codec!.decode(frame);
      _audioIo.playFrame(pcm);
    } catch (_) {}
  }

  void _emitMetrics() {
    if (!_active) return;

    final jitterStats = _jitterBuffer?.stats;
    final metrics = CallMetrics(
      batchesSent: _batchesSent,
      batchesReceived: _batchesReceived,
      duplicates: jitterStats?.duplicates ?? 0,
      lostBatches: _lostBatches,
      outOfOrderBatches: jitterStats?.outOfOrderBatches ?? 0,
      jitterDepthMs: jitterStats?.currentDepthMs ?? 0,
      underruns: jitterStats?.underruns ?? 0,
      aeadFailures: _aeadFailures,
      inFlightSends: _batcher?.stats.inFlightSends ?? 0,
      droppedBatches: _batcher?.stats.batchesDroppedBackpressure ?? 0,
      estimatedCostLamports: _batchesSent * 5000,
    );

    _signalsController.add(MetricsSignal(metrics));
  }

  @override
  Future<void> setMuted({required bool muted}) async {
    _muted = muted;
  }

  @override
  Future<void> stop(HangupReason reason) async {
    if (!_active) return;
    _active = false;

    _playoutTimer?.cancel();
    _metricsTimer?.cancel();
    await _captureSubscription?.cancel();
    await _batcherSubscription?.cancel();
    await _transportSubscription?.cancel();

    if (_params != null) {
      final hangupInstruction = HangupInstruction(
        callId: _params!.session.callId,
        body: HangupBody(reason),
      );

      final streamAddress = deriveStreamAddress(
        callId: _params!.session.callId,
        direction: _params!.session.isCaller
            ? StreamDirection.callerToCallee
            : StreamDirection.calleeToCaller,
      );

      // Best effort hangup send
      try {
        await _transport.publish(
          hangupInstruction,
          mentionAddress: streamAddress,
          skipPreflight: true,
          maxRetries: 0,
        );
      } catch (_) {}
    }

    await _audioIo.stop();
    await _batcher?.dispose();
    _codec?.dispose();
    _codec = null;
    _sealer?.dispose();
    _sealer = null;
    _sessionKeys?.dispose(); // SEC-17 zeroize session keys
    _sessionKeys = null;
    _aliceSession = null;
    _params = null;
    _outboundStreamAddress = null;
    _batchesSent = 0;
    _batchesReceived = 0;
    _firstAudioReceived = false;
    _muted = true;
    _aeadFailures = 0;
  }
}
