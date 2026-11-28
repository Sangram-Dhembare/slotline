import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:slotline_protocol/slotline_protocol.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'rpc_client.dart';

/// Connection health status for the WebSocket stream.
enum SubscriptionHealth { connecting, connected, reconnecting, disconnected }

/// Manages Solana WebSocket `logsSubscribe` and automated gap-filling upon reconnection.
class SubscriptionManager {
  SubscriptionManager({
    required this.wsUri,
    required this.rpcClient,
    this.commitment = 'confirmed',
    this.initialBackoff = const Duration(milliseconds: 500),
    this.maxBackoff = const Duration(seconds: 10),
    this.keepaliveInterval = const Duration(seconds: 20),
    WebSocketChannel Function(Uri uri)? channelFactory,
  }) : _channelFactory = channelFactory ?? WebSocketChannel.connect;

  final Uri wsUri;
  final RpcClient rpcClient;
  final String commitment;
  final Duration initialBackoff;
  final Duration maxBackoff;
  final Duration keepaliveInterval;
  final WebSocketChannel Function(Uri uri) _channelFactory;

  final Map<String, StreamController<ParsedRelayMessage>> _subscriptions = {};
  final Map<int, String> _subIdToAddress = {};
  final Map<int, String> _serverSubIdToAddress = {};
  final Set<String> _processedSignatures = {};
  static const int _maxProcessedSignatures = 2000;

  final StreamController<SubscriptionHealth> _healthController =
      StreamController<SubscriptionHealth>.broadcast();

  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _channelSub;
  Timer? _reconnectTimer;
  Timer? _keepaliveTimer;
  Duration _currentBackoff = const Duration(milliseconds: 500);
  int _rpcId = 0;
  bool _disposed = false;
  bool _connecting = false;
  final Random _random = Random();

  Stream<SubscriptionHealth> get health => _healthController.stream;

  /// Subscribes to relay logs mentioning [mentionAddress].
  Stream<ParsedRelayMessage> subscribe(String mentionAddress) {
    if (_disposed) throw StateError('SubscriptionManager has been disposed');

    var controller = _subscriptions[mentionAddress];
    if (controller == null) {
      controller = StreamController<ParsedRelayMessage>.broadcast(
        onCancel: () {
          _subscriptions.remove(mentionAddress);
        },
      );
      _subscriptions[mentionAddress] = controller;
      if (_channel != null) {
        _sendSubscribe(mentionAddress);
      } else {
        unawaited(connect());
      }
    } else if (_channel == null) {
      unawaited(connect());
    }
    return controller.stream;
  }

  /// Establishes the WebSocket connection.
  Future<void> connect() async {
    if (_disposed || _channel != null || _connecting) return;
    _connecting = true;
    _healthController.add(SubscriptionHealth.connecting);

    try {
      _channel = _channelFactory(wsUri);
      _healthController.add(SubscriptionHealth.connected);
      _currentBackoff = initialBackoff;
      _connecting = false;

      _channelSub = _channel!.stream.listen(
        _onMessage,
        onError: _onError,
        onDone: _onDone,
      );

      // Subscribe to all registered addresses
      for (final address in _subscriptions.keys) {
        _sendSubscribe(address);
      }

      _startKeepalive();
    } catch (_) {
      _connecting = false;
      _scheduleReconnect();
    }
  }

  void _sendSubscribe(String address) {
    if (_channel == null) return;
    final id = ++_rpcId;
    _subIdToAddress[id] = address;
    final payload = {
      'jsonrpc': '2.0',
      'id': id,
      'method': 'logsSubscribe',
      'params': [
        {
          'mentions': [address],
        },
        {'commitment': commitment},
      ],
    };
    _channel!.sink.add(jsonEncode(payload));
  }

  void _startKeepalive() {
    _keepaliveTimer?.cancel();
    _keepaliveTimer = Timer.periodic(keepaliveInterval, (_) {
      final channel = _channel;
      if (_disposed || channel == null) return;
      try {
        channel.sink.add(
          jsonEncode({'jsonrpc': '2.0', 'id': ++_rpcId, 'method': 'getHealth'}),
        );
      } catch (_) {
        _scheduleReconnect();
      }
    });
  }

  void _recordSignature(String signature) {
    if (_processedSignatures.length >= _maxProcessedSignatures &&
        !_processedSignatures.contains(signature)) {
      _processedSignatures.remove(_processedSignatures.first);
    }
    _processedSignatures.add(signature);
  }

  void _onMessage(dynamic raw) {
    try {
      final decoded = jsonDecode(raw.toString()) as Map<String, dynamic>;

      // Subscription confirmation
      if (decoded.containsKey('id') && decoded.containsKey('result')) {
        final reqId = decoded['id'];
        final result = decoded['result'];
        if (reqId is int && result is int) {
          final address = _subIdToAddress.remove(reqId);
          if (address != null) {
            _serverSubIdToAddress[result] = address;
          }
        }
        return;
      }

      // Notification
      if (decoded['method'] == 'logsNotification') {
        final params = decoded['params'] as Map<String, dynamic>;
        final subscriptionId = params['subscription'] as int?;
        final targetAddress = subscriptionId != null
            ? _serverSubIdToAddress[subscriptionId]
            : null;
        final result = params['result'] as Map<String, dynamic>;
        final value = result['value'] as Map<String, dynamic>;

        // Drop notifications with err != null (PROTOCOL.md section 8.2)
        if (value['err'] != null) {
          return;
        }

        final signature = value['signature'] as String?;
        if (signature != null) {
          _recordSignature(signature);
        }

        final logs = value['logs'] as List<dynamic>?;
        if (logs == null) return;

        for (final log in logs) {
          final logStr = log.toString();
          final instruction = parseRelayLogLine(logStr);
          if (instruction != null) {
            _dispatch(instruction, targetAddress: targetAddress);
          }
        }
      }
    } catch (_) {
      // Protocol error on decoding drops silently and counts
    }
  }

  void _dispatch(ParsedRelayMessage instruction, {String? targetAddress}) {
    if (targetAddress != null) {
      final controller = _subscriptions[targetAddress];
      if (controller != null && !controller.isClosed) {
        controller.add(instruction);
      }
      return;
    }
    for (final controller in _subscriptions.values) {
      if (!controller.isClosed) {
        controller.add(instruction);
      }
    }
  }

  void _onError(Object? error) {
    _scheduleReconnect();
  }

  void _onDone() {
    _scheduleReconnect();
  }

  void _scheduleReconnect() {
    if (_disposed) return;
    _healthController.add(SubscriptionHealth.reconnecting);
    _cleanupChannel();

    // Exponential backoff with 20% jitter
    final jitterFactor = 0.8 + (_random.nextDouble() * 0.4);
    final delayMs = (_currentBackoff.inMilliseconds * jitterFactor).toInt();

    _currentBackoff = Duration(
      milliseconds: min(
        (_currentBackoff.inMilliseconds * 2),
        maxBackoff.inMilliseconds,
      ),
    );

    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(Duration(milliseconds: delayMs), () async {
      await connect();
      await _gapFill();
    });
  }

  /// Reconciles missed transactions using getSignaturesForAddress after reconnect.
  Future<void> _gapFill() async {
    for (final address in _subscriptions.keys) {
      try {
        final signatures = await rpcClient.getSignaturesForAddress(address);
        for (final sig in signatures.reversed) {
          if (!_processedSignatures.contains(sig)) {
            _recordSignature(sig);
            final logs = await rpcClient.getTransactionLogs(sig);
            if (logs != null) {
              for (final log in logs) {
                final instruction = parseRelayLogLine(log);
                if (instruction != null) {
                  _dispatch(instruction, targetAddress: address);
                }
              }
            }
          }
        }
      } catch (_) {
        // Gap-fill best effort
      }
    }
  }

  void _cleanupChannel() {
    _keepaliveTimer?.cancel();
    _keepaliveTimer = null;
    _subIdToAddress.clear();
    _serverSubIdToAddress.clear();
    _channelSub?.cancel();
    _channelSub = null;
    _channel?.sink.close();
    _channel = null;
    _connecting = false;
  }

  /// Closes all connections and streams.
  void dispose() {
    if (!_disposed) {
      _disposed = true;
      _reconnectTimer?.cancel();
      _cleanupChannel();
      for (final controller in _subscriptions.values) {
        controller.close();
      }
      _subscriptions.clear();
      _healthController.add(SubscriptionHealth.disconnected);
      _healthController.close();
    }
  }
}
