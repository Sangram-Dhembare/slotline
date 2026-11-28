import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/theme.dart';
import '../../domain/models/app_settings.dart';
import '../cubit/settings_cubit.dart';
import '../cubit/settings_state.dart';

/// Full settings screen matching Screen 4 of ALL_UI design.
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, this.showAppBar = true});

  final bool showAppBar;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final _formKey = GlobalKey<FormState>();

  late TextEditingController _rpcController;
  late TextEditingController _wsController;
  late TextEditingController _programIdController;
  late TextEditingController _priorityFeeController;

  String _selectedCluster = 'local';
  String _selectedCommitment = 'confirmed';
  int _selectedBatchMs = 100;

  @override
  void initState() {
    super.initState();
    final cubit = context.read<SettingsCubit>();
    final s = cubit.state.settings;

    _selectedCluster = s.cluster;
    _selectedCommitment = s.commitment;
    _selectedBatchMs = s.batchMs;

    _rpcController = TextEditingController(text: s.rpcUrl);
    _wsController = TextEditingController(text: s.wsUrl);
    _programIdController = TextEditingController(text: s.relayProgramId);
    _priorityFeeController = TextEditingController(
      text: s.priorityFeeMicroLamports.toString(),
    );
  }

  @override
  void dispose() {
    _rpcController.dispose();
    _wsController.dispose();
    _programIdController.dispose();
    _priorityFeeController.dispose();
    super.dispose();
  }

  void _onClusterSelected(String cluster) {
    setState(() {
      _selectedCluster = cluster;
      if (cluster == 'devnet') {
        _rpcController.text = 'https://api.devnet.solana.com';
        _wsController.text = 'wss://api.devnet.solana.com';
      } else {
        _rpcController.text = 'http://127.0.0.1:8899';
        _wsController.text = 'ws://127.0.0.1:8900';
      }
    });
  }

  Future<void> _saveSettings() async {
    if (!_formKey.currentState!.validate()) return;

    final updated = AppSettings(
      cluster: _selectedCluster,
      rpcUrl: _rpcController.text.trim(),
      wsUrl: _wsController.text.trim(),
      relayProgramId: _programIdController.text.trim(),
      commitment: _selectedCommitment,
      batchMs: _selectedBatchMs,
      priorityFeeMicroLamports:
          int.tryParse(_priorityFeeController.text.trim()) ?? 0,
    );

    final success = await context.read<SettingsCubit>().saveSettings(updated);
    if (!mounted) return;

    if (success) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Settings saved successfully'),
          backgroundColor: AppTheme.liveGreen,
        ),
      );
    } else {
      final failure = context.read<SettingsCubit>().state.failure;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to save settings: ${failure?.code ?? ""}'),
          backgroundColor: AppTheme.dangerRed,
        ),
      );
    }
  }

  Future<void> _resetDefaults() async {
    await context.read<SettingsCubit>().resetToDefaults();
    if (!mounted) return;
    final s = context.read<SettingsCubit>().state.settings;
    setState(() {
      _selectedCluster = s.cluster;
      _selectedCommitment = s.commitment;
      _selectedBatchMs = s.batchMs;
      _rpcController.text = s.rpcUrl;
      _wsController.text = s.wsUrl;
      _programIdController.text = s.relayProgramId;
      _priorityFeeController.text =
          s.priorityFeeMicroLamports.toString();
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Reset to default settings')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textPrimary = AppTheme.getTextPrimary(context);
    final textSecondary = AppTheme.getTextSecondary(context);
    final cardBg = isDark ? AppTheme.darkSurface : const Color(0xFFF9FAFB);
    final inputBg = isDark ? const Color(0xFF242426) : Colors.white;
    final borderColor = AppTheme.getBorderColor(context);

    return Scaffold(
      backgroundColor: AppTheme.getBackgroundColor(context),
      appBar: widget.showAppBar
          ? AppBar(
              centerTitle: false,
              leading: IconButton(
                icon: Icon(
                  Icons.arrow_back_ios_new_rounded,
                  color: textPrimary,
                  size: 20,
                ),
                onPressed: () => context.pop(),
              ),
              title: Text(
                'Settings',
                style: TextStyle(
                  color: textPrimary,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              actions: [
                IconButton(
                  tooltip: 'Reset to Defaults',
                  icon: Icon(
                    Icons.restore_rounded,
                    color: textPrimary,
                  ),
                  onPressed: _resetDefaults,
                ),
              ],
            )
          : null,
      body: BlocConsumer<SettingsCubit, SettingsState>(
        listener: (context, state) {
          if (state.status == SettingsStatus.loaded) {
            _selectedCluster = state.settings.cluster;
            _selectedCommitment = state.settings.commitment;
            _selectedBatchMs = state.settings.batchMs;
            _rpcController.text = state.settings.rpcUrl;
            _wsController.text = state.settings.wsUrl;
            _programIdController.text = state.settings.relayProgramId;
            _priorityFeeController.text =
                state.settings.priorityFeeMicroLamports.toString();
          }
        },
        builder: (context, state) {
          return Form(
            key: _formKey,
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
              children: [
                if (!widget.showAppBar) ...[
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Settings',
                        style: TextStyle(
                          color: textPrimary,
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.4,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Reset to Defaults',
                        icon: Icon(
                          Icons.restore_rounded,
                          color: textPrimary,
                        ),
                        onPressed: _resetDefaults,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                ],
                Text(
                  'Solana Cluster Preset',
                  style: TextStyle(
                    color: textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 10),
                // Segmented Pill Control matching Screen 4 of ALL_UI
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF242426) : const Color(0xFFF3F4F6),
                    borderRadius: BorderRadius.circular(28),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: InkWell(
                          borderRadius: BorderRadius.circular(24),
                          onTap: () => _onClusterSelected('local'),
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            decoration: BoxDecoration(
                              color: _selectedCluster == 'local'
                                  ? (isDark ? Colors.white : const Color(0xFF111111))
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(24),
                            ),
                            child: Center(
                              child: Text(
                                'Localhost',
                                style: TextStyle(
                                  color: _selectedCluster == 'local'
                                      ? (isDark ? Colors.black : Colors.white)
                                      : textSecondary,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 14,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      Expanded(
                        child: InkWell(
                          borderRadius: BorderRadius.circular(24),
                          onTap: () => _onClusterSelected('devnet'),
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            decoration: BoxDecoration(
                              color: _selectedCluster == 'devnet'
                                  ? (isDark ? Colors.white : const Color(0xFF111111))
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(24),
                            ),
                            child: Center(
                              child: Text(
                                'Solana Devnet',
                                style: TextStyle(
                                  color: _selectedCluster == 'devnet'
                                      ? (isDark ? Colors.black : Colors.white)
                                      : textSecondary,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 14,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),
                // Network Endpoints Card
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: cardBg,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: borderColor),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Network Endpoints',
                        style: TextStyle(
                          color: textPrimary,
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: _rpcController,
                        style: TextStyle(fontSize: 14, color: textPrimary),
                        decoration: InputDecoration(
                          labelText: 'RPC Endpoint URL',
                          labelStyle: TextStyle(color: textSecondary),
                          prefixIcon: Icon(
                            Icons.link_rounded,
                            color: textSecondary,
                          ),
                          filled: true,
                          fillColor: inputBg,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: borderColor),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: borderColor),
                          ),
                        ),
                        validator: (value) {
                          if (value == null || value.trim().isEmpty) {
                            return 'RPC URL cannot be empty';
                          }
                          final uri = Uri.tryParse(value.trim());
                          if (uri == null ||
                              (uri.scheme != 'http' && uri.scheme != 'https')) {
                            return 'Must start with http:// or https://';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: _wsController,
                        style: TextStyle(fontSize: 14, color: textPrimary),
                        decoration: InputDecoration(
                          labelText: 'WebSocket Endpoint URL',
                          labelStyle: TextStyle(color: textSecondary),
                          prefixIcon: Icon(
                            Icons.swap_horiz_rounded,
                            color: textSecondary,
                          ),
                          filled: true,
                          fillColor: inputBg,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: borderColor),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: borderColor),
                          ),
                        ),
                        validator: (value) {
                          if (value == null || value.trim().isEmpty) {
                            return 'WebSocket URL cannot be empty';
                          }
                          final uri = Uri.tryParse(value.trim());
                          if (uri == null ||
                              (uri.scheme != 'ws' && uri.scheme != 'wss')) {
                            return 'Must start with ws:// or wss://';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: _programIdController,
                        style: TextStyle(fontSize: 14, color: textPrimary),
                        decoration: InputDecoration(
                          labelText: 'On-Chain Relay Program ID',
                          labelStyle: TextStyle(color: textSecondary),
                          prefixIcon: Icon(
                            Icons.code_rounded,
                            color: textSecondary,
                          ),
                          filled: true,
                          fillColor: inputBg,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: borderColor),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: borderColor),
                          ),
                        ),
                        validator: (value) {
                          if (value == null || value.trim().isEmpty) {
                            return 'Program ID cannot be empty';
                          }
                          return null;
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                // Call & Audio Cadence Card
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: cardBg,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: borderColor),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Call & Audio Cadence',
                        style: TextStyle(
                          color: textPrimary,
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 14),
                      DropdownButtonFormField<int>(
                        value: _selectedBatchMs,
                        dropdownColor: cardBg,
                        decoration: InputDecoration(
                          labelText: 'Audio Batch Cadence',
                          labelStyle: TextStyle(color: textSecondary),
                          prefixIcon: Icon(
                            Icons.access_time_rounded,
                            color: textSecondary,
                          ),
                          filled: true,
                          fillColor: inputBg,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: borderColor),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: borderColor),
                          ),
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: 100,
                            child: Text('100 ms (Lower Latency)'),
                          ),
                          DropdownMenuItem(
                            value: 200,
                            child: Text('200 ms (Standard Cadence)'),
                          ),
                          DropdownMenuItem(
                            value: 400,
                            child: Text('400 ms (Fee Saver)'),
                          ),
                        ],
                        onChanged: (val) {
                          if (val != null) {
                            setState(() => _selectedBatchMs = val);
                          }
                        },
                      ),
                      const SizedBox(height: 14),
                      DropdownButtonFormField<String>(
                        value: _selectedCommitment,
                        dropdownColor: cardBg,
                        decoration: InputDecoration(
                          labelText: 'Commitment Level',
                          labelStyle: TextStyle(color: textSecondary),
                          prefixIcon: Icon(
                            Icons.verified_user_outlined,
                            color: textSecondary,
                          ),
                          filled: true,
                          fillColor: inputBg,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: borderColor),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: borderColor),
                          ),
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: 'processed',
                            child: Text('Processed (Fastest)'),
                          ),
                          DropdownMenuItem(
                            value: 'confirmed',
                            child: Text('Confirmed (Standard)'),
                          ),
                          DropdownMenuItem(
                            value: 'finalized',
                            child: Text('Finalized (Slowest, irrevocable)'),
                          ),
                        ],
                        onChanged: (val) {
                          if (val != null) {
                            setState(() => _selectedCommitment = val);
                          }
                        },
                      ),
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: _priorityFeeController,
                        keyboardType: TextInputType.number,
                        style: TextStyle(fontSize: 14, color: textPrimary),
                        decoration: InputDecoration(
                          labelText: 'Priority Fee (microlamports / CU)',
                          labelStyle: TextStyle(color: textSecondary),
                          prefixIcon: Icon(
                            Icons.speed_rounded,
                            color: textSecondary,
                          ),
                          filled: true,
                          fillColor: inputBg,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: borderColor),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: borderColor),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 28),
                // Full-width Burnt Orange Save Settings Button
                SizedBox(
                  height: 52,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.primarySeed,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(28),
                      ),
                    ),
                    onPressed: state.status == SettingsStatus.loading
                        ? null
                        : _saveSettings,
                    child: state.status == SettingsStatus.loading
                        ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.5,
                              color: Colors.white,
                            ),
                          )
                        : const Text(
                            'Save Settings',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                  ),
                ),
                const SizedBox(height: 24),
              ],
            ),
          );
        },
      ),
    );
  }
}
