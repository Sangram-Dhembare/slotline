import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:get_it/get_it.dart';
import 'package:go_router/go_router.dart';

import '../features/broadcast/presentation/cubit/broadcast_cubit.dart';
import '../features/call/domain/ports/incoming_calls.dart';
import '../features/call/presentation/bloc/call_bloc.dart';
import '../features/call/presentation/bloc/call_event.dart';
import '../features/call/presentation/bloc/call_state.dart';
import '../features/contacts/presentation/cubit/contacts_cubit.dart';
import '../features/settings/presentation/cubit/settings_cubit.dart';
import '../features/wallet/presentation/cubit/wallet_cubit.dart';
import '../features/wallet/presentation/cubit/wallet_state.dart';
import 'config/app_config.dart';
import 'router.dart';
import 'theme.dart';

/// Root Slotline application widget.
class SlotlineApp extends StatefulWidget {
  const SlotlineApp({super.key, required this.config});

  final AppConfig config;

  @override
  State<SlotlineApp> createState() => _SlotlineAppState();
}

class _SlotlineAppState extends State<SlotlineApp> {
  late final GoRouter _router;

  @override
  void initState() {
    super.initState();
    _router = createRouter(widget.config);

    final GetIt getIt = GetIt.instance;
    if (getIt.isRegistered<WalletCubit>()) {
      final account = getIt<WalletCubit>().state.account;
      if (account != null && getIt.isRegistered<IncomingCalls>()) {
        getIt<IncomingCalls>().listenToWallet(account.walletPubkey);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final GetIt getIt = GetIt.instance;

    return MultiBlocProvider(
      providers: [
        BlocProvider<WalletCubit>(
          create: (_) => getIt<WalletCubit>()..loadOrCreate(),
        ),
        BlocProvider<ContactsCubit>(
          create: (_) => getIt<ContactsCubit>()..loadContacts(),
        ),
        BlocProvider<CallBloc>(create: (_) => getIt<CallBloc>()),
        BlocProvider<SettingsCubit>(
          create: (_) => getIt<SettingsCubit>()..loadSettings(),
        ),
        BlocProvider<BroadcastCubit>(
          create: (_) => getIt<BroadcastCubit>(),
        ),
      ],
      child: MultiBlocListener(
        listeners: [
          BlocListener<WalletCubit, WalletState>(
            listenWhen: (prev, curr) => curr.account != null,
            listener: (context, state) {
              if (state.account != null &&
                  getIt.isRegistered<IncomingCalls>()) {
                getIt<IncomingCalls>().listenToWallet(
                  state.account!.walletPubkey,
                );
              }
            },
          ),
          BlocListener<CallBloc, CallState>(
            listener: (context, state) {
              if (state is CallIncoming) {
                _router.go('/incoming');
              } else if (state is CallRinging ||
                  state is CallConnecting ||
                  state is CallConnected) {
                _router.go('/call');
              } else if (state is CallEnded) {
                _router.go('/home');
                context.read<CallBloc>().add(const Reset());
              }
            },
          ),
        ],
        child: ValueListenableBuilder<ThemeMode>(
          valueListenable: appThemeNotifier,
          builder: (context, themeMode, _) {
            return MaterialApp.router(
              title: 'Slotline',
              theme: AppTheme.light,
              darkTheme: AppTheme.dark,
              themeMode: themeMode,
              routerConfig: _router,
              debugShowCheckedModeBanner: false,
            );
          },
        ),
      ),
    );
  }
}
