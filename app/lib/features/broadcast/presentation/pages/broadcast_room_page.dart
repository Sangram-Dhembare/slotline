import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:slotline_solana/slotline_solana.dart';

import '../../../../app/theme.dart';
import '../cubit/broadcast_cubit.dart';
import '../cubit/broadcast_state.dart';

/// Active Solana broadcast radio room styled with clean minimal white & burnt orange brand design,
/// fully responsive to Light and Dark mode.
class BroadcastRoomPage extends StatefulWidget {
  const BroadcastRoomPage({super.key});

  @override
  State<BroadcastRoomPage> createState() => _BroadcastRoomPageState();
}

class _BroadcastRoomPageState extends State<BroadcastRoomPage> {
  bool _isHandsFreeMode = false;

  @override
  Widget build(BuildContext context) {
    final textPrimary = AppTheme.getTextPrimary(context);

    return BlocConsumer<BroadcastCubit, BroadcastState>(
      listener: (context, state) {
        if (state.error != null) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(state.error!),
              backgroundColor: AppTheme.dangerRed,
            ),
          );
        }
      },
      builder: (context, state) {
        final channel = state.tunedChannel;

        if (channel == null) {
          if (state.loading) {
            return Scaffold(
              backgroundColor: AppTheme.getBackgroundColor(context),
              body: Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const CircularProgressIndicator(color: AppTheme.primarySeed),
                    const SizedBox(height: 16),
                    Text(
                      'Tuning into Solana Channel...',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                        color: textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            );
          }
          return Scaffold(
            backgroundColor: AppTheme.getBackgroundColor(context),
            appBar: AppBar(
              title: const Text('Broadcast Radio'),
            ),
            body: Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.radio_rounded, size: 64, color: AppTheme.textMuted),
                  const SizedBox(height: 16),
                  Text(
                    'No channel currently tuned in.',
                    style: TextStyle(color: AppTheme.getTextSecondary(context)),
                  ),
                  const SizedBox(height: 16),
                  ElevatedButton(
                    onPressed: () => context.go('/broadcast'),
                    child: const Text('Select a Channel'),
                  ),
                ],
              ),
            ),
          );
        }

        return Scaffold(
          backgroundColor: AppTheme.getBackgroundColor(context),
          appBar: AppBar(
            centerTitle: false,
            backgroundColor: AppTheme.getBackgroundColor(context),
            leading: IconButton(
              icon: Icon(
                Icons.arrow_back_ios_new_rounded,
                color: textPrimary,
                size: 20,
              ),
              onPressed: () => context.pop(),
            ),
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  channel.name,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: textPrimary,
                  ),
                ),
                Text(
                  channel.frequencyLabel,
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppTheme.primarySeed,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            actions: [
              IconButton(
                tooltip: 'Leave Channel',
                icon: const Icon(
                  Icons.power_settings_new_rounded,
                  color: AppTheme.dangerRed,
                ),
                onPressed: () async {
                  await context.read<BroadcastCubit>().leaveChannel();
                  if (context.mounted) {
                    context.pop();
                  }
                },
              ),
            ],
          ),
          body: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              child: Column(
                children: [
                  _buildHeaderCard(context, state),
                  const SizedBox(height: 14),
                  _buildLiveStatusCard(context, state),
                  const SizedBox(height: 16),
                  _buildModeSelector(context),
                  const SizedBox(height: 28),
                  _buildPttButton(context, state),
                  const SizedBox(height: 28),
                  _buildAuraStreamBadge(context),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildHeaderCard(BuildContext context, BroadcastState state) {
    final channel = state.tunedChannel!;
    final base58Addr = Base58.encode(channel.routingAddress);
    final shortAddr = base58Addr.length > 14
        ? '${base58Addr.substring(0, 7)}...${base58Addr.substring(base58Addr.length - 7)}'
        : base58Addr;
    final textPrimary = AppTheme.getTextPrimary(context);
    final textSecondary = AppTheme.getTextSecondary(context);
    final cardBg = AppTheme.getCardColor(context);
    final borderColor = AppTheme.getBorderColor(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  channel.name,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 17,
                    color: textPrimary,
                    letterSpacing: -0.3,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF2C1E19) : const Color(0xFFFCEEE9),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Text(
                  'Live Channel',
                  style: TextStyle(
                    fontSize: 11,
                    color: AppTheme.primarySeed,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            channel.description,
            style: TextStyle(
              color: textSecondary,
              fontSize: 13,
            ),
          ),
          Divider(height: 22, color: borderColor),
          Row(
            children: [
              Icon(
                Icons.hub_outlined,
                size: 15,
                color: textSecondary,
              ),
              const SizedBox(width: 6),
              Text(
                'Solana Routing PDA: ',
                style: TextStyle(
                  fontSize: 11,
                  color: textSecondary,
                  fontWeight: FontWeight.w500,
                ),
              ),
              Expanded(
                child: Text(
                  shortAddr,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontFamily: 'monospace',
                    fontWeight: FontWeight.w600,
                    color: textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () {
                  Clipboard.setData(ClipboardData(text: base58Addr));
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Channel routing PDA copied to clipboard'),
                    ),
                  );
                },
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Icon(
                    Icons.copy_rounded,
                    size: 14,
                    color: textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildLiveStatusCard(BuildContext context, BroadcastState state) {
    final bool isTx = state.isTransmitting;
    final bool isRx = state.isReceivingAudio;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textSecondary = AppTheme.getTextSecondary(context);
    final borderColor = AppTheme.getBorderColor(context);

    final Color badgeColor = isTx
        ? AppTheme.dangerRed
        : isRx
            ? AppTheme.liveGreen
            : AppTheme.primarySeed;

    final Color cardBg = isTx
        ? (isDark ? const Color(0xFF2D1618) : const Color(0xFFFEF2F2))
        : isRx
            ? (isDark ? const Color(0xFF142D20) : const Color(0xFFF0FDF4))
            : AppTheme.getCardColor(context);

    final Color cardBorder = isTx
        ? const Color(0xFFFCA5A5)
        : isRx
            ? const Color(0xFF86EFAC)
            : borderColor;

    final String statusText = isTx
        ? 'ON AIR • TRANSMITTING TO SOLANA'
        : isRx
            ? 'LIVE AUDIO INCOMING'
            : 'FREQUENCY CLEAR';

    final String subText = isTx
        ? 'Broadcasting unencrypted voice to all channel listeners'
        : isRx
            ? (state.activeBroadcaster != null
                ? (state.activeBroadcaster!.length > 6
                    ? 'Speaker: ${state.activeBroadcaster!.substring(0, 6)}...'
                    : 'Speaker: ${state.activeBroadcaster}')
                : 'Broadcaster speaking...')
            : 'AuraStream™ DSP monitoring channel logs';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: cardBorder),
      ),
      child: Column(
        children: [
          Row(
            children: [
              if (isTx || isRx) ...[
                Container(
                  width: 9,
                  height: 9,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: badgeColor,
                    boxShadow: [
                      BoxShadow(
                        color: badgeColor.withOpacity(0.4),
                        blurRadius: 6,
                        spreadRadius: 1,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Text(
                  statusText,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                    color: badgeColor,
                    letterSpacing: 0.3,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerLeft,
            child: Text(
              subText,
              style: TextStyle(
                fontSize: 12,
                color: textSecondary,
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Packets: ${state.packetsReceived}',
                style: TextStyle(
                  fontSize: 11,
                  color: textSecondary,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const Text(
                'Listening: 0 SOL (Free)',
                style: TextStyle(
                  fontSize: 11,
                  color: AppTheme.liveGreen,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildModeSelector(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textSecondary = AppTheme.getTextSecondary(context);

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF242426) : const Color(0xFFF3F4F6),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: () => setState(() => _isHandsFreeMode = false),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 9),
                decoration: BoxDecoration(
                  color: !_isHandsFreeMode
                      ? AppTheme.primarySeed
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(20),
                ),
                alignment: Alignment.center,
                child: Text(
                  'Push-to-Talk (Hold)',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: !_isHandsFreeMode
                        ? Colors.white
                        : textSecondary,
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: () => setState(() => _isHandsFreeMode = true),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 9),
                decoration: BoxDecoration(
                  color: _isHandsFreeMode
                      ? AppTheme.primarySeed
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(20),
                ),
                alignment: Alignment.center,
                child: Text(
                  'Hands-Free (Toggle)',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: _isHandsFreeMode
                        ? Colors.white
                        : textSecondary,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPttButton(BuildContext context, BroadcastState state) {
    final isTx = state.isTransmitting;
    final cubit = context.read<BroadcastCubit>();
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Column(
      children: [
        GestureDetector(
          onTapDown: !_isHandsFreeMode
              ? (_) {
                  HapticFeedback.heavyImpact();
                  cubit.startTransmitting();
                }
              : null,
          onTapUp: !_isHandsFreeMode
              ? (_) {
                  HapticFeedback.lightImpact();
                  cubit.stopTransmitting();
                }
              : null,
          onTapCancel: !_isHandsFreeMode ? () => cubit.stopTransmitting() : null,
          onTap: _isHandsFreeMode
              ? () {
                  HapticFeedback.mediumImpact();
                  if (isTx) {
                    cubit.stopTransmitting();
                  } else {
                    cubit.startTransmitting();
                  }
                }
              : null,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            width: 170,
            height: 170,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: isTx
                  ? AppTheme.primarySeed
                  : (isDark ? const Color(0xFF2C1E19) : const Color(0xFFFCEEE9)),
              border: Border.all(
                color: isTx ? const Color(0xFFA83F17) : AppTheme.primarySeed,
                width: isTx ? 4 : 2.5,
              ),
              boxShadow: [
                BoxShadow(
                  color: isTx
                      ? const Color(0x66C04A1C)
                      : (isDark ? const Color(0x11000000) : const Color(0x22C04A1C)),
                  blurRadius: isTx ? 28 : 16,
                  spreadRadius: isTx ? 6 : 2,
                ),
              ],
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  isTx ? Icons.mic_rounded : Icons.mic_none_rounded,
                  size: 52,
                  color: isTx ? Colors.white : AppTheme.primarySeed,
                ),
                const SizedBox(height: 8),
                Text(
                  isTx
                      ? 'TRANSMITTING'
                      : (_isHandsFreeMode ? 'TAP TO SPEAK' : 'HOLD TO TALK'),
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                    color: isTx ? Colors.white : AppTheme.primarySeed,
                    letterSpacing: 0.8,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        Text(
          _isHandsFreeMode
              ? (isTx ? 'Tap button to stop' : 'Tap button to broadcast continuously')
              : 'Press and hold while speaking to broadcast',
          style: TextStyle(
            fontSize: 12,
            color: AppTheme.getTextSecondary(context),
          ),
        ),
      ],
    );
  }

  Widget _buildAuraStreamBadge(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: AppTheme.getCardColor(context),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppTheme.getBorderColor(context)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.auto_awesome_rounded,
            size: 14,
            color: AppTheme.primarySeed,
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              'Powered by AuraStream™ DSP Engine',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: AppTheme.getTextSecondary(context),
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
