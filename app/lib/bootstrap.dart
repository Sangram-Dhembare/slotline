import 'dart:async';
import 'package:flutter/widgets.dart';

import 'app/app.dart';
import 'app/config/app_config.dart';
import 'app/config/flavor.dart';
import 'app/di/injection.dart';
import 'core/logging/app_logger.dart';
import 'features/call/domain/ports/incoming_calls.dart';
import 'features/wallet/domain/repositories/wallet_repository.dart';

/// Initializes configuration, DI, error zones, and launches [SlotlineApp].
Future<void> bootstrap(Flavor flavor, {AppConfig? overrideConfig}) async {
  WidgetsFlutterBinding.ensureInitialized();

  final AppConfig config = overrideConfig ?? AppConfig.fromEnvironment(flavor);

  // Initialize service locator
  await configureDependencies(sl, config);

  final AppLogger logger = sl<AppLogger>();
  logger.info(
    'Bootstrapping Slotline (${config.flavor.name} flavor, cluster=${config.cluster})',
  );

  // Automatically bind incoming calls to the loaded wallet
  if (sl.isRegistered<WalletRepository>() && sl.isRegistered<IncomingCalls>()) {
    final accountResult = await sl<WalletRepository>().loadOrCreate();
    if (accountResult.isOk) {
      sl<IncomingCalls>().listenToWallet(accountResult.unwrap().walletPubkey);
    }
  }

  runApp(SlotlineApp(config: config));
}
