import 'dart:async';
import 'dart:typed_data';

import 'package:slotline_protocol/slotline_protocol.dart';
import 'package:slotline_solana/slotline_solana.dart';

import '../../wallet/domain/models/wallet_account.dart';

/// Dynamic Solana stream transport that obtains the user's active wallet account
/// and signs real on-chain relay transactions sent to the local validator or devnet.
class DynamicSolanaStreamTransport implements StreamTransport {
  DynamicSolanaStreamTransport({
    required this.rpcClient,
    required this.subscriptionManager,
    required this.relayProgramId,
    required this.getWalletAccount,
  });

  final RpcClient rpcClient;
  final SubscriptionManager subscriptionManager;
  final Uint8List relayProgramId;
  final FutureOr<WalletAccount?> Function() getWalletAccount;
  WalletAccount? _activeAccount;

  void setActiveAccount(WalletAccount account) {
    _activeAccount = account;
  }

  Uint8List? _cachedBlockhash;
  DateTime? _blockhashFetchedAt;
  Future<Uint8List>? _blockhashInFlight;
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

    final existing = _blockhashInFlight;
    if (existing != null) {
      return existing;
    }

    final future = () async {
      try {
        final blockhashStr = await rpcClient.getLatestBlockhash();
        _cachedBlockhash = Base58.decode(blockhashStr);
        _blockhashFetchedAt = DateTime.now();
        return _cachedBlockhash!;
      } finally {
        _blockhashInFlight = null;
      }
    }();
    _blockhashInFlight = future;
    return future;
  }

  @override
  Future<void> publish(
    RelayInstruction instruction, {
    required Uint8List mentionAddress,
    bool skipPreflight = false,
    int maxRetries = 0,
  }) async {
    if (_disposed)
      throw StateError('DynamicSolanaStreamTransport has been disposed');

    final account = _activeAccount ?? await getWalletAccount();
    if (account == null) {
      throw StateError('Cannot publish transaction: wallet account not loaded');
    }

    final blockhash = await _getRecentBlockhash();
    final messageBytes = RelayTransactionBuilder.buildMessage(
      senderPubkey: account.walletPubkey,
      mentionPubkey: mentionAddress,
      relayProgramId: relayProgramId,
      recentBlockhash: blockhash,
      instructionData: instruction.encode(),
    );

    final txBytes = await RelayTransactionBuilder.signAndSerialize(
      messageBytes: messageBytes,
      signerKeyPair: account.keyPair,
    );

    await rpcClient.sendTransaction(
      txBytes,
      skipPreflight: skipPreflight,
      maxRetries: maxRetries,
    );
  }

  @override
  Stream<ParsedRelayMessage> subscribe(Uint8List routingAddress) {
    if (_disposed)
      throw StateError('DynamicSolanaStreamTransport has been disposed');
    final b58 = Base58.encode(routingAddress);
    return subscriptionManager.subscribe(b58);
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
  }
}
