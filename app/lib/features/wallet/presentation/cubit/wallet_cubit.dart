import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/result/result.dart';
import '../../domain/models/wallet_account.dart';
import '../../domain/repositories/wallet_repository.dart';
import 'wallet_state.dart';

/// Cubit managing dedicated call wallet lifecycle, balance, and hot-wallet warnings.
class WalletCubit extends Cubit<WalletState> {
  WalletCubit({required WalletRepository walletRepository})
    : _walletRepository = walletRepository,
      super(const WalletState());

  final WalletRepository _walletRepository;

  /// Loads the existing wallet from secure storage or generates a new one.
  Future<void> loadOrCreate() async {
    emit(state.copyWith(status: WalletStatus.loading));

    final Result<WalletAccount> result = await _walletRepository.loadOrCreate();
    if (result.isErr) {
      emit(
        state.copyWith(
          status: WalletStatus.error,
          failure: (result as Err<WalletAccount>).failure,
        ),
      );
      return;
    }

    final WalletAccount account = result.unwrap();
    final Result<int> balanceResult = await _walletRepository.balance();
    final int balance = balanceResult.isOk ? balanceResult.unwrap() : 0;

    final bool isHot = balance >= WalletState.hotWalletThresholdLamports;
    final bool isLow = balance < WalletState.lowFundsThresholdLamports;

    emit(
      state.copyWith(
        status: WalletStatus.loaded,
        account: account,
        balanceLamports: balance,
        isHotWalletWarning: isHot,
        isLowFundsWarning: isLow,
      ),
    );
  }

  /// Refreshes current on-chain wallet balance.
  Future<void> refreshBalance() async {
    final Result<int> result = await _walletRepository.balance();
    if (result.isOk) {
      final int balance = result.unwrap();
      final bool isHot = balance >= WalletState.hotWalletThresholdLamports;
      final bool isLow = balance < WalletState.lowFundsThresholdLamports;

      emit(
        state.copyWith(
          balanceLamports: balance,
          isHotWalletWarning: isHot,
          isLowFundsWarning: isLow,
        ),
      );
    }
  }

  /// Requests dev airdrop on local validator / devnet.
  Future<void> requestAirdrop(int lamports) async {
    final Result<void> result = await _walletRepository.requestAirdrop(
      lamports,
    );
    if (result.isOk) {
      await refreshBalance();
    } else {
      emit(state.copyWith(failure: (result as Err<void>).failure));
    }
  }
}
