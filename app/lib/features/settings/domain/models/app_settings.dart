import 'package:equatable/equatable.dart';

/// User-configurable application and network settings.
final class AppSettings extends Equatable {
  const AppSettings({
    required this.cluster,
    required this.rpcUrl,
    required this.wsUrl,
    required this.relayProgramId,
    this.commitment = 'confirmed',
    this.batchMs = 200,
    this.priorityFeeMicroLamports = 0,
  });

  final String cluster;
  final String rpcUrl;
  final String wsUrl;
  final String relayProgramId;
  final String commitment;
  final int batchMs;
  final int priorityFeeMicroLamports;

  AppSettings copyWith({
    String? cluster,
    String? rpcUrl,
    String? wsUrl,
    String? relayProgramId,
    String? commitment,
    int? batchMs,
    int? priorityFeeMicroLamports,
  }) {
    return AppSettings(
      cluster: cluster ?? this.cluster,
      rpcUrl: rpcUrl ?? this.rpcUrl,
      wsUrl: wsUrl ?? this.wsUrl,
      relayProgramId: relayProgramId ?? this.relayProgramId,
      commitment: commitment ?? this.commitment,
      batchMs: batchMs ?? this.batchMs,
      priorityFeeMicroLamports:
          priorityFeeMicroLamports ?? this.priorityFeeMicroLamports,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'cluster': cluster,
    'rpcUrl': rpcUrl,
    'wsUrl': wsUrl,
    'relayProgramId': relayProgramId,
    'commitment': commitment,
    'batchMs': batchMs,
    'priorityFeeMicroLamports': priorityFeeMicroLamports,
  };

  factory AppSettings.fromJson(Map<String, dynamic> json) {
    return AppSettings(
      cluster: json['cluster'] as String? ?? 'local',
      rpcUrl: json['rpcUrl'] as String? ?? 'http://127.0.0.1:8899',
      wsUrl: json['wsUrl'] as String? ?? 'ws://127.0.0.1:8900',
      relayProgramId:
          json['relayProgramId'] as String? ??
          '7A235mQSQhGDBPq8YAYdXiwWGBM1PkTLvqETABQ7qgSK',
      commitment: json['commitment'] as String? ?? 'confirmed',
      batchMs: json['batchMs'] as int? ?? 200,
      priorityFeeMicroLamports: json['priorityFeeMicroLamports'] as int? ?? 0,
    );
  }

  @override
  List<Object?> get props => <Object?>[
    cluster,
    rpcUrl,
    wsUrl,
    relayProgramId,
    commitment,
    batchMs,
    priorityFeeMicroLamports,
  ];
}
