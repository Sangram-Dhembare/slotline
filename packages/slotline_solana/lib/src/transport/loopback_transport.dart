import 'dart:async';
import 'dart:math';
import 'dart:typed_data';
import 'package:slotline_protocol/slotline_protocol.dart';
import '../subscription_manager.dart';
import 'stream_transport.dart';

/// Network impairment configuration for loopback simulation (M4-03).
final class ImpairmentConfig {
  const ImpairmentConfig({
    this.packetLossRate = 0.0,
    this.duplicationRate = 0.0,
    this.delay = Duration.zero,
    this.jitter = Duration.zero,
    this.reorder = false,
  });

  /// Fraction of packets dropped (0.0 to 1.0).
  final double packetLossRate;

  /// Fraction of packets duplicated (0.0 to 1.0).
  final double duplicationRate;

  /// Base one-way latency.
  final Duration delay;

  /// Symmetric jitter around base latency (+/- jitter).
  final Duration jitter;

  /// Whether packets may be reordered.
  final bool reorder;
}

/// In-memory shared message hub for peer-to-peer loopback simulation.
class LoopbackHub {
  LoopbackHub({this.config = const ImpairmentConfig(), Random? random})
    : _random = random ?? Random();

  final ImpairmentConfig config;
  final Random _random;

  final Map<String, List<StreamController<ParsedRelayMessage>>> _subscribers =
      {};
  int droppedPackets = 0;
  int deliveredPackets = 0;
  int duplicatedPackets = 0;

  String _key(Uint8List address) =>
      address.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

  void registerSubscriber(
    Uint8List address,
    StreamController<ParsedRelayMessage> controller,
  ) {
    final key = _key(address);
    _subscribers.putIfAbsent(key, () => []).add(controller);
  }

  void unregisterSubscriber(
    Uint8List address,
    StreamController<ParsedRelayMessage> controller,
  ) {
    final key = _key(address);
    final list = _subscribers[key];
    if (list != null) {
      list.remove(controller);
      if (list.isEmpty) _subscribers.remove(key);
    }
  }

  static ParsedRelayMessage toParsedMessage(
    RelayInstruction instruction,
    Uint8List signer,
  ) {
    switch (instruction) {
      case RingInstruction ring:
        return ParsedRingMessage(
          signer: signer,
          callId: ring.callId,
          body: ring.body,
        );
      case AnswerInstruction answer:
        return ParsedAnswerMessage(
          signer: signer,
          callId: answer.callId,
          body: answer.body,
        );
      case AudioInstruction audio:
        return ParsedAudioMessage(
          signer: signer,
          callId: audio.callId,
          seq: audio.seq,
          sealed: audio.sealed,
        );
      case HangupInstruction hangup:
        return ParsedHangupMessage(
          signer: signer,
          callId: hangup.callId,
          body: hangup.body,
        );
    }
  }

  void deliver({
    required RelayInstruction instruction,
    required Uint8List mentionAddress,
    required Uint8List signer,
  }) {
    // 1. Packet loss check
    if (config.packetLossRate > 0 &&
        _random.nextDouble() < config.packetLossRate) {
      droppedPackets++;
      return;
    }

    // 2. Latency and jitter calculation
    var delayMs = config.delay.inMilliseconds;
    if (config.jitter.inMilliseconds > 0) {
      final jitterMs =
          _random.nextInt(config.jitter.inMilliseconds * 2 + 1) -
          config.jitter.inMilliseconds;
      delayMs = max(0, delayMs + jitterMs);
    }

    final parsed = toParsedMessage(instruction, signer);

    void dispatch() {
      final key = _key(mentionAddress);
      final targets = _subscribers[key];
      if (targets != null) {
        for (final target in targets) {
          if (!target.isClosed) {
            target.add(parsed);
            deliveredPackets++;
          }
        }
      }
    }

    if (delayMs > 0) {
      Timer(Duration(milliseconds: delayMs), dispatch);
    } else {
      scheduleMicrotask(dispatch);
    }

    // 3. Duplication check
    if (config.duplicationRate > 0 &&
        _random.nextDouble() < config.duplicationRate) {
      duplicatedPackets++;
      final dupDelay = delayMs + _random.nextInt(20) + 5;
      Timer(Duration(milliseconds: dupDelay), dispatch);
    }
  }
}

/// Loopback transport implementing [StreamTransport] over an in-memory [LoopbackHub].
class LoopbackTransport implements StreamTransport {
  LoopbackTransport({required this.hub, required this.signerAddress});

  final LoopbackHub hub;
  final Uint8List signerAddress;

  final List<StreamController<ParsedRelayMessage>> _controllers = [];
  final StreamController<SubscriptionHealth> _healthController =
      StreamController<SubscriptionHealth>.broadcast();

  bool _disposed = false;

  @override
  Stream<SubscriptionHealth> get health => _healthController.stream;

  @override
  Future<void> publish(
    RelayInstruction instruction, {
    required Uint8List mentionAddress,
    bool skipPreflight = false,
    int maxRetries = 0,
  }) async {
    if (_disposed) throw StateError('LoopbackTransport has been disposed');
    hub.deliver(
      instruction: instruction,
      mentionAddress: mentionAddress,
      signer: signerAddress,
    );
  }

  @override
  Stream<ParsedRelayMessage> subscribe(Uint8List routingAddress) {
    if (_disposed) throw StateError('LoopbackTransport has been disposed');

    final controller = StreamController<ParsedRelayMessage>.broadcast();
    _controllers.add(controller);
    hub.registerSubscriber(routingAddress, controller);

    controller.onCancel = () {
      hub.unregisterSubscriber(routingAddress, controller);
      _controllers.remove(controller);
    };

    return controller.stream;
  }

  @override
  Future<void> dispose() async {
    if (!_disposed) {
      _disposed = true;
      for (final c in _controllers) {
        c.close();
      }
      _controllers.clear();
      _healthController.close();
    }
  }
}
