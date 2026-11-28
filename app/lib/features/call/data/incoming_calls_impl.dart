import 'dart:async';
import 'dart:typed_data';

import 'package:slotline_protocol/slotline_protocol.dart';
import 'package:slotline_solana/slotline_solana.dart';

import '../domain/models/call_models.dart';
import '../domain/ports/incoming_calls.dart';

/// Implementation of [IncomingCalls] listening on the user's inbox routing address.
class IncomingCallsImpl implements IncomingCalls {
  IncomingCallsImpl({
    required StreamTransport transport,
    Uint8List? userWalletPubkey,
  }) : _transport = transport {
    if (userWalletPubkey != null) {
      listenToWallet(userWalletPubkey);
    }
  }

  final StreamTransport _transport;
  final StreamController<IncomingRing> _controller =
      StreamController<IncomingRing>.broadcast();

  StreamSubscription<ParsedRelayMessage>? _subscription;

  @override
  Stream<IncomingRing> get rings => _controller.stream;

  @override
  void listenToWallet(Uint8List userWalletPubkey) {
    _subscription?.cancel();
    final Uint8List inboxAddress = deriveInboxAddress(userWalletPubkey);
    _subscription = _transport.subscribe(inboxAddress).listen(_handleInbound);
  }

  void _handleInbound(ParsedRelayMessage message) {
    if (message is! ParsedRingMessage) return;

    final callerAddress = Base58.encode(message.body.callerWallet);
    final ring = IncomingRing(
      callId: message.callId,
      callerWalletAddress: callerAddress,
      callerPubkey: message.body.callerWallet,
      ringBody: message.body,
      receivedAt: DateTime.now(),
    );

    _controller.add(ring);
  }

  Future<void> dispose() async {
    await _subscription?.cancel();
    await _controller.close();
  }
}
