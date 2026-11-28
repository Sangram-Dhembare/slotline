import 'dart:typed_data';
import 'package:slotline_protocol/slotline_protocol.dart';
import '../subscription_manager.dart';

/// Transport contract for sending and receiving relay instructions.
abstract interface class StreamTransport {
  /// Publishes a relay instruction to the network.
  ///
  /// For AUDIO:
  /// - `skipPreflight: true`
  /// - `maxRetries: 0`
  /// - never retried
  Future<void> publish(
    RelayInstruction instruction, {
    required Uint8List mentionAddress,
    bool skipPreflight = false,
    int maxRetries = 0,
  });

  /// Subscribes to incoming instructions on [routingAddress].
  Stream<ParsedRelayMessage> subscribe(Uint8List routingAddress);

  /// Connection health stream.
  Stream<SubscriptionHealth> get health;

  /// Disposes transport resources.
  Future<void> dispose();
}
