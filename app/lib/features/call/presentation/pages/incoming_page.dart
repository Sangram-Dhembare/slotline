import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../app/theme.dart';
import '../bloc/call_bloc.dart';
import '../bloc/call_event.dart';
import '../bloc/call_state.dart';

/// Incoming call notification screen matching Screen 5 of ALL_UI design with Light & Dark support.
class IncomingPage extends StatelessWidget {
  const IncomingPage({super.key});

  CallBloc? _tryGetCallBloc(BuildContext context) {
    try {
      return context.read<CallBloc>();
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final callBloc = _tryGetCallBloc(context);
    final textPrimary = AppTheme.getTextPrimary(context);
    final textSecondary = AppTheme.getTextSecondary(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (callBloc == null) {
      return Scaffold(
        backgroundColor: AppTheme.getBackgroundColor(context),
        appBar: AppBar(
          centerTitle: true,
          backgroundColor: AppTheme.getBackgroundColor(context),
          title: Text(
            'Incoming Call',
            style: TextStyle(
              color: textPrimary,
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        body: const Center(
          child: Text('No active call bloc'),
        ),
      );
    }

    return BlocBuilder<CallBloc, CallState>(
      builder: (context, state) {
        final caller = state is CallIncoming
            ? state.ring.callerWalletAddress
            : 'vivo';
        final peerName = caller.length > 12
            ? '${caller.substring(0, 4)}...${caller.substring(caller.length - 4)}'
            : caller;

        return Scaffold(
          backgroundColor: AppTheme.getBackgroundColor(context),
          appBar: AppBar(
            centerTitle: true,
            backgroundColor: AppTheme.getBackgroundColor(context),
            leading: const SizedBox.shrink(),
            title: Text(
              'Incoming Call',
              style: TextStyle(
                color: textPrimary,
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          body: SafeArea(
            child: Column(
              children: [
                const Spacer(flex: 2),
                // Large circular avatar matching Screen 5
                Center(
                  child: Container(
                    width: 110,
                    height: 110,
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF2C2C2E) : const Color(0xFFF3F4F6),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.person_rounded,
                      size: 64,
                      color: textSecondary,
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                // Peer Name
                Text(
                  peerName,
                  style: TextStyle(
                    color: textPrimary,
                    fontSize: 28,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.5,
                  ),
                ),
                const SizedBox(height: 8),
                // Encryption indicator
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(
                      Icons.lock_rounded,
                      size: 16,
                      color: AppTheme.liveGreen,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Secure Call • ChaCha20-Poly1305',
                      style: TextStyle(
                        fontSize: 13,
                        color: textSecondary,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
                const Spacer(flex: 3),
                // Bottom Decline and Accept Buttons matching Screen 5
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 48, vertical: 32),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      // Decline button: Pale peach/pink circle with tilted red icon
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          InkWell(
                            borderRadius: BorderRadius.circular(40),
                            onTap: () {
                              context.read<CallBloc>().add(const CallDeclined());
                            },
                            child: Container(
                              width: 76,
                              height: 76,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: isDark ? const Color(0xFF2D1618) : const Color(0xFFFCEEE9),
                              ),
                              child: const Icon(
                                Icons.call_end_rounded,
                                color: AppTheme.dangerRed,
                                size: 36,
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'Decline',
                            style: TextStyle(
                              color: textSecondary,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                      // Accept button: Burnt orange circle with white phone icon
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          InkWell(
                            borderRadius: BorderRadius.circular(40),
                            onTap: () {
                              context.read<CallBloc>().add(const CallAccepted());
                            },
                            child: Container(
                              width: 76,
                              height: 76,
                              decoration: const BoxDecoration(
                                shape: BoxShape.circle,
                                color: AppTheme.primarySeed,
                                boxShadow: [
                                  BoxShadow(
                                    color: Color(0x33C04A1C),
                                    blurRadius: 16,
                                    offset: Offset(0, 6),
                                  ),
                                ],
                              ),
                              child: const Icon(
                                Icons.call_rounded,
                                color: Colors.white,
                                size: 36,
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'Accept',
                            style: TextStyle(
                              color: textPrimary,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
              ],
            ),
          ),
        );
      },
    );
  }
}
