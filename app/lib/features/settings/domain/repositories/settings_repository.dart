import '../../../../core/result/result.dart';
import '../models/app_settings.dart';

/// Repository for persisting and retrieving user-configured network and call settings.
abstract interface class SettingsRepository {
  /// Loads saved settings or returns initial defaults from config.
  Future<Result<AppSettings>> loadSettings();

  /// Persists validated settings.
  Future<Result<void>> saveSettings(AppSettings settings);

  /// Resets settings back to active cluster defaults.
  Future<Result<AppSettings>> resetToDefaults();
}
