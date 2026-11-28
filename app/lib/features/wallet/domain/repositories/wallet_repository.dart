import '../../../../core/result/result.dart';
import '../models/wallet_account.dart';

/// Abstract domain repository for wallet identity and balances.
abstract interface class WalletRepository {
  /// Loads existing wallet account from secure storage or generates a fresh one.
  Future<Result<WalletAccount>> loadOrCreate();

  /// Queries current on-chain balance in lamports.
  Future<Result<int>> balance();

  /// Requests a dev airdrop on local validator / devnet clusters.
  Future<Result<void>> requestAirdrop(int lamports);

  /// Current cached wallet account, if loaded.
  WalletAccount? get currentAccount;
}
