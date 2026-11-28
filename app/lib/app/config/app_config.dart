import 'flavor.dart';

/// Configuration exception thrown on invalid or conflicting parameters.
final class ConfigException implements Exception {
  const ConfigException(this.message);
  final String message;

  @override
  String toString() => 'ConfigException: $message';
}

/// Immutable application configuration loaded at bootstrap.
final class AppConfig {
  const AppConfig({
    required this.flavor,
    required this.cluster,
    required this.rpcUrl,
    required this.wsUrl,
    required this.relayProgramId,
    this.commitment = 'confirmed',
    this.batchMs = 200,
    this.logLevel = 'info',
    this.allowCleartextLocal = false,
  });

  /// The active build flavor.
  final Flavor flavor;

  /// Target Solana cluster ('local', 'devnet', 'mainnet').
  final String cluster;

  /// Solana JSON-RPC HTTP endpoint.
  final String rpcUrl;

  /// Solana WebSocket pub/sub endpoint.
  final String wsUrl;

  /// On-chain relay program address in Base58.
  final String relayProgramId;

  /// Default transaction and subscription commitment level ('confirmed').
  final String commitment;

  /// Audio batch duration in milliseconds (default 200 ms).
  final int batchMs;

  /// App logging level ('debug', 'info', 'warn', 'error').
  final String logLevel;

  /// Whether cleartext HTTP to localhost / LAN is permitted (dev only).
  final bool allowCleartextLocal;

  /// Builds and validates an [AppConfig] from a map and flavor.
  factory AppConfig.fromMap({
    required Map<String, dynamic> map,
    required Flavor flavor,
  }) {
    final String cluster = (map['CLUSTER'] as String? ?? '')
        .trim()
        .toLowerCase();
    if (cluster.isEmpty) {
      throw const ConfigException(
        'CLUSTER must be specified (local, devnet, mainnet)',
      );
    }

    if (cluster == 'mainnet' && flavor != Flavor.prod) {
      throw const ConfigException('Mainnet cluster requires the prod flavor');
    }

    final String rpcUrl = (map['RPC_URL'] as String? ?? '').trim();
    if (rpcUrl.isEmpty) {
      throw const ConfigException('RPC_URL cannot be empty');
    }

    final String wsUrl = (map['WS_URL'] as String? ?? '').trim();
    if (wsUrl.isEmpty) {
      throw const ConfigException('WS_URL cannot be empty');
    }

    final String relayProgramId = (map['RELAY_PROGRAM_ID'] as String? ?? '')
        .trim();
    final String commitment = (map['COMMITMENT'] as String? ?? 'confirmed')
        .trim();
    final int batchMs =
        int.tryParse(map['BATCH_MS']?.toString() ?? '200') ?? 200;
    final String logLevel = (map['LOG_LEVEL'] as String? ?? 'info').trim();
    final bool allowCleartextLocal =
        map['ALLOW_CLEARTEXT_LOCAL']?.toString().toLowerCase() == 'true';

    return AppConfig(
      flavor: flavor,
      cluster: cluster,
      rpcUrl: rpcUrl,
      wsUrl: wsUrl,
      relayProgramId: relayProgramId,
      commitment: commitment,
      batchMs: batchMs,
      logLevel: logLevel,
      allowCleartextLocal: allowCleartextLocal,
    );
  }

  /// Builds config from compile-time environment defines (`--dart-define-from-file`)
  /// with sensible fallback defaults for dev flavor.
  factory AppConfig.fromEnvironment(Flavor flavor) {
    const String envCluster = String.fromEnvironment('CLUSTER');
    final String defaultCluster = flavor.isDev ? 'local' : '';
    final String cluster = envCluster.isNotEmpty ? envCluster : defaultCluster;

    const String envRpc = String.fromEnvironment('RPC_URL');
    final String defaultRpc = flavor.isDev ? 'http://127.0.0.1:8899' : '';
    final String rpcUrl = envRpc.isNotEmpty ? envRpc : defaultRpc;

    const String envWs = String.fromEnvironment('WS_URL');
    final String defaultWs = flavor.isDev ? 'ws://127.0.0.1:8900' : '';
    final String wsUrl = envWs.isNotEmpty ? envWs : defaultWs;

    const String envProgram = String.fromEnvironment('RELAY_PROGRAM_ID');
    final String defaultProgram =
        flavor.isDev ? '7A235mQSQhGDBPq8YAYdXiwWGBM1PkTLvqETABQ7qgSK' : '';
    final String relayProgramId =
        envProgram.isNotEmpty ? envProgram : defaultProgram;

    return AppConfig.fromMap(
      map: <String, dynamic>{
        'CLUSTER': cluster,
        'RPC_URL': rpcUrl,
        'WS_URL': wsUrl,
        'RELAY_PROGRAM_ID': relayProgramId,
        'COMMITMENT': const String.fromEnvironment(
          'COMMITMENT',
          defaultValue: 'confirmed',
        ),
        'BATCH_MS': const String.fromEnvironment(
          'BATCH_MS',
          defaultValue: '200',
        ),
        'LOG_LEVEL': const String.fromEnvironment(
          'LOG_LEVEL',
          defaultValue: 'debug',
        ),
        'ALLOW_CLEARTEXT_LOCAL': const String.fromEnvironment(
          'ALLOW_CLEARTEXT_LOCAL',
          defaultValue: 'true',
        ),
      },
      flavor: flavor,
    );
  }
}
