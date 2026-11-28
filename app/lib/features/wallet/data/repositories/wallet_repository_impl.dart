import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:slotline_crypto/slotline_crypto.dart';
import 'package:slotline_solana/slotline_solana.dart';

import '../../../../core/failure/failure.dart';
import '../../../../core/result/result.dart';
import '../../../../core/storage/secure_storage.dart';
import '../../domain/models/wallet_account.dart';
import '../../domain/repositories/wallet_repository.dart';

/// Secure-storage backed implementation of [WalletRepository].
class WalletRepositoryImpl implements WalletRepository {
  WalletRepositoryImpl({
    required SecureStorage secureStorage,
    required RpcClient rpcClient,
  }) : _secureStorage = secureStorage,
       _rpcClient = rpcClient;

  final SecureStorage _secureStorage;
  final RpcClient _rpcClient;

  static const String _walletKeyStorageKey = 'slotline_call_wallet_seed';
  static const String _x25519KeyStorageKey = 'slotline_static_x25519_seed';
  static const String _kemKeyStorageKey = 'slotline_static_kem_seed';

  WalletAccount? _cachedAccount;

  @override
  WalletAccount? get currentAccount => _cachedAccount;

  @override
  Future<Result<WalletAccount>> loadOrCreate() async {
    if (_cachedAccount != null) {
      return Ok<WalletAccount>(_cachedAccount!);
    }

    try {
      final String? walletB64 = await _secureStorage.read(_walletKeyStorageKey);
      final String? x25519B64 = await _secureStorage.read(_x25519KeyStorageKey);
      final String? kemB64 = await _secureStorage.read(_kemKeyStorageKey);

      final Ed25519 ed25519Algorithm = Ed25519();
      final X25519 x25519Algorithm = X25519();

      SimpleKeyPair walletKeyPair;
      SimpleKeyPair x25519KeyPair;
      MlKemKeyPair kemKeyPair;

      if (walletB64 != null && x25519B64 != null) {
        // Restore existing keys
        final Uint8List walletSeed = base64Decode(walletB64);
        final Uint8List x25519Seed = base64Decode(x25519B64);

        walletKeyPair = await ed25519Algorithm.newKeyPairFromSeed(walletSeed);
        x25519KeyPair = await x25519Algorithm.newKeyPairFromSeed(x25519Seed);
      } else {
        // Generate new keypairs with CSPRNG
        walletKeyPair = await ed25519Algorithm.newKeyPair();
        x25519KeyPair = await x25519Algorithm.newKeyPair();

        final SimpleKeyPairData walletData = await walletKeyPair.extract();
        final SimpleKeyPairData x25519Data = await x25519KeyPair.extract();

        // Persist seed bytes to hardware-backed secure storage (SEC-03)
        await _secureStorage.write(
          _walletKeyStorageKey,
          base64Encode(walletData.bytes),
        );
        await _secureStorage.write(
          _x25519KeyStorageKey,
          base64Encode(x25519Data.bytes),
        );
      }

      if (kemB64 != null) {
        final Uint8List kemSeed = base64Decode(kemB64);
        kemKeyPair = MlKem512.keyGenInternal(
          kemSeed.sublist(0, 32),
          kemSeed.sublist(32, 64),
        );
      } else {
        final random = Random.secure();
        final Uint8List kemSeed = Uint8List(64);
        for (var i = 0; i < 64; i++) {
          kemSeed[i] = random.nextInt(256);
        }
        kemKeyPair = MlKem512.keyGenInternal(
          kemSeed.sublist(0, 32),
          kemSeed.sublist(32, 64),
        );
        await _secureStorage.write(
          _kemKeyStorageKey,
          base64Encode(kemSeed),
        );
      }

      final SimplePublicKey walletPk = await walletKeyPair.extractPublicKey();
      final SimplePublicKey x25519Pk = await x25519KeyPair.extractPublicKey();

      final Uint8List walletPubkeyBytes = Uint8List.fromList(walletPk.bytes);
      final Uint8List x25519PubkeyBytes = Uint8List.fromList(x25519Pk.bytes);
      final String address = Base58.encode(walletPubkeyBytes);

      _cachedAccount = WalletAccount(
        walletAddress: address,
        walletPubkey: walletPubkeyBytes,
        keyPair: walletKeyPair,
        staticX25519KeyPair: x25519KeyPair,
        staticX25519Pubkey: x25519PubkeyBytes,
        staticKemKeyPair: kemKeyPair,
      );

      return Ok<WalletAccount>(_cachedAccount!);
    } catch (_) {
      return const Err<WalletAccount>(
        CryptoFailure('wallet_load_or_create_failed'),
      );
    }
  }

  @override
  Future<Result<int>> balance() async {
    final Result<WalletAccount> accountResult = await loadOrCreate();
    if (accountResult.isErr) {
      return Err<int>((accountResult as Err<WalletAccount>).failure);
    }

    final WalletAccount account = accountResult.unwrap();
    try {
      final int bal = await _rpcClient.getBalance(account.walletAddress);
      return Ok<int>(bal);
    } catch (_) {
      return const Err<int>(ChainFailure('balance_fetch_failed'));
    }
  }

  @override
  Future<Result<void>> requestAirdrop(int lamports) async {
    final Result<WalletAccount> accountResult = await loadOrCreate();
    if (accountResult.isErr) {
      return Err<void>((accountResult as Err<WalletAccount>).failure);
    }

    final WalletAccount account = accountResult.unwrap();
    try {
      await _rpcClient.requestAirdrop(account.walletAddress, lamports);
      return const Ok<void>(null);
    } catch (_) {
      return const Err<void>(ChainFailure('airdrop_failed'));
    }
  }
}
