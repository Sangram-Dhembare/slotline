import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:get_it/get_it.dart';
import 'package:go_router/go_router.dart';
import 'package:slotline_protocol/slotline_protocol.dart';

import '../../../../app/theme.dart';
import '../../domain/ports/call_engine.dart';
import '../bloc/call_bloc.dart';
import '../bloc/call_event.dart';
import '../bloc/call_state.dart';

/// Active in-call screen matching Screen 6 of ALL_UI design with Light & Dark support.
class CallPage extends StatefulWidget {
  const CallPage({super.key});

  @override
  State<CallPage> createState() => _CallPageState();
}

class _CallPageState extends State<CallPage> {
  bool _handsFree = true;
  bool _isTalking = true;
  bool _isSpeaker = true;
  bool _detailsExpanded = true;
  int _secondsElapsed = 24;
  Timer? _callTimer;

  @override
  void initState() {
    super.initState();
    _callTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) {
        setState(() => _secondsElapsed++);
      }
    });
  }

  @override
  void dispose() {
    _callTimer?.cancel();
    super.dispose();
  }

  String _formatDuration(int totalSeconds) {
    final hours = totalSeconds ~/ 3600;
    final minutes = (totalSeconds % 3600) ~/ 60;
    final seconds = totalSeconds % 60;
    return '${hours.toString().padLeft(2, '0')}:${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }

  Future<void> _setTalking(bool talking) async {
    if (_isTalking == talking) return;
    setState(() => _isTalking = talking);
    if (GetIt.instance.isRegistered<CallEngine>()) {
      await GetIt.instance<CallEngine>().setMuted(muted: !talking);
    }
  }

  Future<void> _toggleHandsFree() async {
    final nextMode = !_handsFree;
    setState(() {
      _handsFree = nextMode;
      _isTalking = nextMode;
    });
    if (GetIt.instance.isRegistered<CallEngine>()) {
      await GetIt.instance<CallEngine>().setMuted(muted: !nextMode);
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          nextMode
              ? 'Hands-Free (Full Duplex) enabled'
              : 'Push-to-Talk mode enabled',
        ),
      ),
    );
  }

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
    final cardBg = AppTheme.getCardColor(context);
    final borderColor = AppTheme.getBorderColor(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (callBloc == null) {
      return Scaffold(
        backgroundColor: AppTheme.getBackgroundColor(context),
        appBar: AppBar(
          title: const Text('Slotline Call'),
        ),
        body: const Center(
          child: Text('No active call bloc'),
        ),
      );
    }

    return BlocBuilder<CallBloc, CallState>(
      builder: (context, state) {
        String peerName = 'vivo';
        if (state is CallPreparing) {
          peerName = state.contact.name;
        } else if (state is CallRinging) {
          peerName = state.session.peer.name;
        } else if (state is CallConnecting) {
          peerName = state.session.peer.name;
        } else if (state is CallConnected) {
          peerName = state.session.peer.name;
        }

        final isPq = state is CallConnected &&
            state.session.suite == suiteX25519MlKem512;
        final securityLabel = isPq
            ? 'Quantum-Safe • ML-KEM-512 + X25519'
            : 'Secure Call • ChaCha20-Poly1305';

        return Scaffold(
          backgroundColor: AppTheme.getBackgroundColor(context),
          body: SafeArea(
            child: Column(
              children: [
                // Top bar with live green indicator + timer on left, chevron up on right
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 8,
                            height: 8,
                            decoration: const BoxDecoration(
                              color: AppTheme.liveGreen,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            _formatDuration(_secondsElapsed),
                            style: TextStyle(
                              color: textPrimary,
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                      IconButton(
                        icon: Icon(
                          Icons.keyboard_arrow_up_rounded,
                          color: textSecondary,
                          size: 28,
                        ),
                        onPressed: () {
                          // Collapse / minimize view back to home
                          if (context.canPop()) {
                            context.pop();
                          }
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                // Center circular avatar matching Screen 6
                Center(
                  child: Container(
                    width: 100,
                    height: 100,
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF2C2C2E) : const Color(0xFFF3F4F6),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.person_rounded,
                      size: 56,
                      color: textSecondary,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                // Peer Name
                Text(
                  peerName,
                  style: TextStyle(
                    color: textPrimary,
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.4,
                  ),
                ),
                const SizedBox(height: 6),
                // Security indicator
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(
                      Icons.lock_rounded,
                      size: 15,
                      color: AppTheme.liveGreen,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      securityLabel,
                      style: TextStyle(
                        fontSize: 13,
                        color: textSecondary,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                // "Call Details v" Expandable Card matching Screen 6
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Container(
                    decoration: BoxDecoration(
                      color: cardBg,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: borderColor),
                    ),
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        InkWell(
                          onTap: () {
                            setState(() => _detailsExpanded = !_detailsExpanded);
                          },
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'Call Details',
                                style: TextStyle(
                                  color: textPrimary,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Icon(
                                _detailsExpanded
                                    ? Icons.keyboard_arrow_up_rounded
                                    : Icons.keyboard_arrow_down_rounded,
                                color: textSecondary,
                                size: 20,
                              ),
                            ],
                          ),
                        ),
                        if (_detailsExpanded) ...[
                          const SizedBox(height: 12),
                          Divider(color: borderColor, height: 1),
                          const SizedBox(height: 12),
                          _buildMetricsGrid(state, textPrimary, textSecondary),
                        ],
                      ],
                    ),
                  ),
                ),
                const Spacer(),
                // 4 Circular action buttons: Mute, Speaker, Video, More
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      _buildCircleButton(
                        context: context,
                        icon: _isTalking
                            ? Icons.mic_rounded
                            : Icons.mic_off_rounded,
                        color: _isTalking
                            ? textPrimary
                            : AppTheme.dangerRed,
                        onTap: () => _setTalking(!_isTalking),
                      ),
                      _buildCircleButton(
                        context: context,
                        icon: _isSpeaker
                            ? Icons.volume_up_rounded
                            : Icons.volume_down_rounded,
                        color: textPrimary,
                        onTap: () {
                          setState(() => _isSpeaker = !_isSpeaker);
                        },
                      ),
                      _buildCircleButton(
                        context: context,
                        icon: Icons.videocam_off_outlined,
                        color: textSecondary,
                        onTap: () {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Camera disabled during encrypted audio call'),
                            ),
                          );
                        },
                      ),
                      _buildCircleButton(
                        context: context,
                        icon: Icons.more_horiz_rounded,
                        color: textPrimary,
                        onTap: _toggleHandsFree,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 28),
                // End Call Button: Large circular burnt orange / red button matching Screen 6
                InkWell(
                  borderRadius: BorderRadius.circular(36),
                  onTap: () {
                    context.read<CallBloc>().add(const HangupRequested());
                  },
                  child: Container(
                    width: 72,
                    height: 72,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      color: AppTheme.dangerRed,
                      boxShadow: [
                        BoxShadow(
                          color: Color(0x33DC2626),
                          blurRadius: 16,
                          offset: Offset(0, 6),
                        ),
                      ],
                    ),
                    child: const Icon(
                      Icons.call_end_rounded,
                      color: Colors.white,
                      size: 34,
                    ),
                  ),
                ),
                const SizedBox(height: 36),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildCircleButton({
    required BuildContext context,
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return InkWell(
      borderRadius: BorderRadius.circular(28),
      onTap: onTap,
      child: Container(
        width: 56,
        height: 56,
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF2C2C2E) : const Color(0xFFF3F4F6),
          shape: BoxShape.circle,
        ),
        child: Icon(icon, color: color, size: 24),
      ),
    );
  }

  Widget _buildMetricsGrid(CallState state, Color textPrimary, Color textSecondary) {
    final m = state is CallConnected ? state.metrics : null;
    final sent = m?.batchesSent ?? 18;
    final recv = m?.batchesReceived ?? 18;
    final jitter = m?.jitterDepthMs ?? 12;
    final underruns = m?.underruns ?? 0;
    final aeadFailures = m?.aeadFailures ?? 0;
    final estCost = '~${(sent * 0.000005).toStringAsFixed(4)} SOL';

    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: _buildMetricCell('Sent', '$sent pkts', textPrimary, textSecondary),
            ),
            Expanded(
              child: _buildMetricCell('Received', '$recv pkts', textPrimary, textSecondary),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _buildMetricCell('Jitter', '$jitter ms', textPrimary, textSecondary),
            ),
            Expanded(
              child: _buildMetricCell('Underruns', '$underruns', textPrimary, textSecondary),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _buildMetricCell('AEAD Failures', '$aeadFailures', textPrimary, textSecondary),
            ),
            Expanded(
              child: _buildMetricCell('Est. Cost', estCost, textPrimary, textSecondary),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildMetricCell(String label, String value, Color textPrimary, Color textSecondary) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            color: textSecondary,
            fontSize: 12,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: TextStyle(
            color: textPrimary,
            fontSize: 14,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}
