import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import 'package:slotline_protocol/slotline_protocol.dart';
import '../base58.dart';
import '../rpc_client.dart';
import '../subscription_manager.dart';
import '../transaction_builder.dart';
import 'stream_transport.dart';

/// Full Solana transport implementing [StreamTransport] over RPC and WebSocket.
class SolanaStreamTransport implements StreamTransport {
  SolanaStreamTransport({
    required this.rpcClient,
    required this.subscriptionManager,
    required this.signerKeyPair,
    required this.signerPubkey,
    required this.relayProgramId,
  });

  final RpcClient rpcClient;
  final SubscriptionManager subscriptionManager;
  final SimpleKeyPair signerKeyPair;
  final Uint8List signerPubkey;
  final Uint8List relayProgramId;

  Uint8List? _cachedBlockhash;
  DateTime? _blockhashFetchedAt;
  bool _disposed = false;

  @override
  Stream<SubscriptionHealth> get health => subscriptionManager.health;

  Future<Uint8List> _getRecentBlockhash() async {
    final now = DateTime.now();
    if (_cachedBlockhash != null &&
        _blockhashFetchedAt != null &&
        now.difference(_blockhashFetchedAt!) < blockhashRefresh) {
      return _cachedBlockhash!;
    }

    final blockhashStr = await rpcClient.getLatestBlockhash();
    _cachedBlockhash = Base58.decode(blockhashStr);
    _blockhashFetchedAt = now;
    return _cachedBlockhash!;
  }

  @override
  Future<void> publish(
    RelayInstruction instruction, {
    required Uint8List mentionAddress,
    bool skipPreflight = false,
    int maxRetries = 0,
  }) async {
    if (_disposed) throw StateError('SolanaStreamTransport has been disposed');

    final blockhash = await _getRecentBlockhash();
    final messageBytes = RelayTransactionBuilder.buildMessage(
      senderPubkey: signerPubkey,
      mentionPubkey: mentionAddress,
      relayProgramId: relayProgramId,
      recentBlockhash: blockhash,
      instructionData: instruction.encode(),
    );

    final txBytes = await RelayTransactionBuilder.signAndSerialize(
      messageBytes: messageBytes,
      signerKeyPair: signerKeyPair,
    );

    await rpcClient.sendTransaction(
      txBytes,
      skipPreflight: skipPreflight,
      maxRetries: maxRetries,
    );
  }

  @override
  Stream<ParsedRelayMessage> subscribe(Uint8List routingAddress) {
    if (_disposed) throw StateError('SolanaStreamTransport has been disposed');
    final b58 = Base58.encode(routingAddress);
    return subscriptionManager.subscribe(b58);
  }

  @override
  Future<void> dispose() async {
    if (!_disposed) {
      _disposed = true;
      subscriptionManager.dispose();
      rpcClient.dispose();
    }
  }
}
