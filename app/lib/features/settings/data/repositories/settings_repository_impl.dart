import 'dart:convert';

import '../../../../core/failure/failure.dart';
import '../../../../core/result/result.dart';
import '../../../../core/storage/secure_storage.dart';
import '../../../../app/config/app_config.dart';
import '../../domain/models/app_settings.dart';
import '../../domain/repositories/settings_repository.dart';

/// Storage-backed implementation of [SettingsRepository].
class SettingsRepositoryImpl implements SettingsRepository {
  SettingsRepositoryImpl({
    required SecureStorage storage,
    required AppConfig config,
  }) : _storage = storage,
       _defaultSettings = AppSettings(
         cluster: config.cluster,
         rpcUrl: config.rpcUrl,
         wsUrl: config.wsUrl,
         relayProgramId: config.relayProgramId,
         commitment: config.commitment,
         batchMs: config.batchMs,
         priorityFeeMicroLamports: 0,
       );

  final SecureStorage _storage;
  final AppSettings _defaultSettings;

  static const String _storageKey = 'slotline_app_settings_v1';

  @override
  Future<Result<AppSettings>> loadSettings() async {
    try {
      final jsonStr = await _storage.read(_storageKey);
      if (jsonStr == null) {
        return Ok<AppSettings>(_defaultSettings);
      }

      final Map<String, dynamic> map =
          jsonDecode(jsonStr) as Map<String, dynamic>;
      return Ok<AppSettings>(AppSettings.fromJson(map));
    } catch (_) {
      return Ok<AppSettings>(_defaultSettings);
    }
  }

  @override
  Future<Result<void>> saveSettings(AppSettings settings) async {
    // Validate URLs
    final rpcUri = Uri.tryParse(settings.rpcUrl);
    if (rpcUri == null ||
        (rpcUri.scheme != 'http' && rpcUri.scheme != 'https')) {
      return const Err<void>(
        ValidationFailure('RPC URL must start with http:// or https://'),
      );
    }

    final wsUri = Uri.tryParse(settings.wsUrl);
    if (wsUri == null || (wsUri.scheme != 'ws' && wsUri.scheme != 'wss')) {
      return const Err<void>(
        ValidationFailure('WebSocket URL must start with ws:// or wss://'),
      );
    }

    if (settings.batchMs < 20 || settings.batchMs > 1000) {
      return const Err<void>(
        ValidationFailure('Batch cadence must be between 20 ms and 1000 ms'),
      );
    }

    try {
      final jsonStr = jsonEncode(settings.toJson());
      await _storage.write(_storageKey, jsonStr);
      return const Ok<void>(null);
    } catch (_) {
      return const Err<void>(StorageFailure('Failed to save settings'));
    }
  }

  @override
  Future<Result<AppSettings>> resetToDefaults() async {
    try {
      await _storage.delete(_storageKey);
      return Ok<AppSettings>(_defaultSettings);
    } catch (_) {
      return Ok<AppSettings>(_defaultSettings);
    }
  }
}
