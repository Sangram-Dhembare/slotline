import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/result/result.dart';
import '../../domain/models/app_settings.dart';
import '../../domain/repositories/settings_repository.dart';
import 'settings_state.dart';

/// Cubit managing settings persistence, validation, and cluster preset switching.
class SettingsCubit extends Cubit<SettingsState> {
  SettingsCubit({required SettingsRepository settingsRepository})
    : _repository = settingsRepository,
      super(const SettingsState());

  final SettingsRepository _repository;

  Future<void> loadSettings() async {
    emit(state.copyWith(status: SettingsStatus.loading));
    final result = await _repository.loadSettings();
    if (result.isOk) {
      emit(
        state.copyWith(
          status: SettingsStatus.loaded,
          settings: result.unwrap(),
        ),
      );
    } else {
      emit(
        state.copyWith(
          status: SettingsStatus.error,
          failure: (result as Err<AppSettings>).failure,
        ),
      );
    }
  }

  Future<bool> saveSettings(AppSettings newSettings) async {
    emit(state.copyWith(status: SettingsStatus.loading));
    final result = await _repository.saveSettings(newSettings);
    if (result.isOk) {
      emit(
        state.copyWith(
          status: SettingsStatus.saved,
          settings: newSettings,
        ),
      );
      return true;
    } else {
      emit(
        state.copyWith(
          status: SettingsStatus.error,
          failure: (result as Err<void>).failure,
        ),
      );
      return false;
    }
  }

  void switchClusterPreset(String cluster) {
    if (cluster == 'devnet') {
      emit(
        state.copyWith(
          settings: state.settings.copyWith(
            cluster: 'devnet',
            rpcUrl: 'https://api.devnet.solana.com',
            wsUrl: 'wss://api.devnet.solana.com',
            relayProgramId: '7A235mQSQhGDBPq8YAYdXiwWGBM1PkTLvqETABQ7qgSK',
          ),
        ),
      );
    } else {
      emit(
        state.copyWith(
          settings: state.settings.copyWith(
            cluster: 'local',
            rpcUrl: 'http://127.0.0.1:8899',
            wsUrl: 'ws://127.0.0.1:8900',
            relayProgramId: '7A235mQSQhGDBPq8YAYdXiwWGBM1PkTLvqETABQ7qgSK',
          ),
        ),
      );
    }
  }

  Future<void> resetToDefaults() async {
    emit(state.copyWith(status: SettingsStatus.loading));
    final result = await _repository.resetToDefaults();
    if (result.isOk) {
      emit(
        state.copyWith(
          status: SettingsStatus.saved,
          settings: result.unwrap(),
        ),
      );
    } else {
      emit(
        state.copyWith(
          status: SettingsStatus.error,
          failure: (result as Err<AppSettings>).failure,
        ),
      );
    }
  }
}
