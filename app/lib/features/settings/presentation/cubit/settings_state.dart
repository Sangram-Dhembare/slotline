import 'package:equatable/equatable.dart';

import '../../../../core/failure/failure.dart';
import '../../domain/models/app_settings.dart';

enum SettingsStatus { initial, loading, loaded, saved, error }

final class SettingsState extends Equatable {
  const SettingsState({
    this.status = SettingsStatus.initial,
    this.settings = const AppSettings(
      cluster: 'local',
      rpcUrl: 'http://127.0.0.1:8899',
      wsUrl: 'ws://127.0.0.1:8900',
      relayProgramId: '7A235mQSQhGDBPq8YAYdXiwWGBM1PkTLvqETABQ7qgSK',
    ),
    this.failure,
  });

  final SettingsStatus status;
  final AppSettings settings;
  final Failure? failure;

  SettingsState copyWith({
    SettingsStatus? status,
    AppSettings? settings,
    Failure? failure,
  }) {
    return SettingsState(
      status: status ?? this.status,
      settings: settings ?? this.settings,
      failure: failure,
    );
  }

  @override
  List<Object?> get props => <Object?>[status, settings, failure];
}
