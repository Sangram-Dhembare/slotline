import 'package:equatable/equatable.dart';

import '../../../../core/failure/failure.dart';
import '../../domain/models/wallet_account.dart';

/// Status of wallet operations.
enum WalletStatus { initial, loading, loaded, error }

/// Immutable state of the wallet feature.
final class WalletState extends Equatable {
  const WalletState({
    this.status = WalletStatus.initial,
    this.account,
    this.balanceLamports = 0,
    this.isHotWalletWarning = false,
    this.isLowFundsWarning = false,
    this.failure,
  });

  final WalletStatus status;
  final WalletAccount? account;
  final int balanceLamports;

  /// Persistent warning shown when hot wallet holds > 0.5 SOL (SEC-13).
  final bool isHotWalletWarning;

  /// Warning shown when balance drops below 15,000 lamports.
  final bool isLowFundsWarning;

  final Failure? failure;

  /// Threshold above which hot-wallet warning is triggered (0.5 SOL = 500,000,000 lamports).
  static const int hotWalletThresholdLamports = 500000000;

  /// Minimum balance threshold to send at least 3 transactions (15,000 lamports).
  static const int lowFundsThresholdLamports = 15000;

  WalletState copyWith({
    WalletStatus? status,
    WalletAccount? account,
    int? balanceLamports,
    bool? isHotWalletWarning,
    bool? isLowFundsWarning,
    Failure? failure,
  }) {
    return WalletState(
      status: status ?? this.status,
      account: account ?? this.account,
      balanceLamports: balanceLamports ?? this.balanceLamports,
      isHotWalletWarning: isHotWalletWarning ?? this.isHotWalletWarning,
      isLowFundsWarning: isLowFundsWarning ?? this.isLowFundsWarning,
      failure: failure ?? this.failure,
    );
  }

  @override
  List<Object?> get props => <Object?>[
    status,
    account,
    balanceLamports,
    isHotWalletWarning,
    isLowFundsWarning,
    failure,
  ];
}
