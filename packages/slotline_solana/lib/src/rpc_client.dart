import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;

/// Typed exception for Solana JSON-RPC errors.
final class RpcException implements Exception {
  const RpcException(this.code, this.message, [this.data]);

  final int code;
  final String message;
  final Object? data;

  @override
  String toString() => 'RpcException($code): $message ${data ?? ""}';
}

/// Solana JSON-RPC HTTP client for Slotline.
class RpcClient {
  RpcClient({required this.rpcUri, http.Client? httpClient})
    : _httpClient = httpClient ?? http.Client();

  final Uri rpcUri;
  final http.Client _httpClient;
  int _requestId = 0;
  bool _disposed = false;

  int _nextId() => ++_requestId;

  /// Sends a raw JSON-RPC request to the validator.
  Future<dynamic> _call(
    String method,
    List<dynamic> params, {
    Duration timeout = const Duration(seconds: 5),
  }) async {
    if (_disposed) throw StateError('RpcClient has been disposed');

    final payload = {
      'jsonrpc': '2.0',
      'id': _nextId(),
      'method': method,
      'params': params,
    };

    final response = await _httpClient
        .post(
          rpcUri,
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode(payload),
        )
        .timeout(timeout);

    if (response.statusCode != 200) {
      throw RpcException(
        response.statusCode,
        'HTTP error: ${response.statusCode} ${response.reasonPhrase}',
      );
    }

    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    if (decoded.containsKey('error')) {
      final err = decoded['error'] as Map<String, dynamic>;
      throw RpcException(
        err['code'] as int? ?? -1,
        err['message'] as String? ?? 'Unknown RPC error',
        err['data'],
      );
    }

    return decoded['result'];
  }

  /// Fetches the latest 32-byte blockhash from the validator.
  Future<String> getLatestBlockhash({String commitment = 'confirmed'}) async {
    final result = await _call('getLatestBlockhash', [
      {'commitment': commitment},
    ]);
    final value = result['value'] as Map<String, dynamic>;
    return value['blockhash'] as String;
  }

  /// Fetches the account balance in lamports.
  Future<int> getBalance(
    String pubkey, {
    String commitment = 'confirmed',
  }) async {
    final result = await _call('getBalance', [
      pubkey,
      {'commitment': commitment},
    ]);
    return (result['value'] as num).toInt();
  }

  /// Sends a raw signed legacy transaction.
  ///
  /// For AUDIO:
  /// - `skipPreflight: true`
  /// - `maxRetries: 0`
  Future<String> sendTransaction(
    Uint8List txBytes, {
    bool skipPreflight = false,
    int maxRetries = 0,
    String preflightCommitment = 'confirmed',
    Duration timeout = const Duration(seconds: 3),
  }) async {
    final b64 = base64.encode(txBytes);
    final result = await _call('sendTransaction', [
      b64,
      {
        'encoding': 'base64',
        'skipPreflight': skipPreflight,
        'maxRetries': maxRetries,
        'preflightCommitment': preflightCommitment,
      },
    ], timeout: timeout);
    return result as String;
  }

  /// Queries transaction signatures for a routing address (used for gap-fill).
  Future<List<String>> getSignaturesForAddress(
    String address, {
    int limit = 20,
    String commitment = 'confirmed',
  }) async {
    final result = await _call('getSignaturesForAddress', [
      address,
      {'limit': limit, 'commitment': commitment},
    ]);
    final list = result as List<dynamic>;
    return list
        .map((item) => (item as Map<String, dynamic>)['signature'] as String)
        .toList();
  }

  /// Fetches execution log messages for a given transaction signature.
  Future<List<String>?> getTransactionLogs(
    String signature, {
    String commitment = 'confirmed',
  }) async {
    final result = await _call('getTransaction', [
      signature,
      {
        'encoding': 'json',
        'commitment': commitment,
        'maxSupportedTransactionVersion': 0,
      },
    ]);
    if (result == null) return null;
    final meta = result['meta'] as Map<String, dynamic>?;
    if (meta == null) return null;
    final logMessages = meta['logMessages'] as List<dynamic>?;
    return logMessages?.map((e) => e.toString()).toList();
  }

  /// Requests an airdrop of lamports on local or devnet clusters.
  Future<String> requestAirdrop(
    String pubkey,
    int lamports, {
    String commitment = 'confirmed',
  }) async {
    final result = await _call('requestAirdrop', [
      pubkey,
      lamports,
      {'commitment': commitment},
    ]);
    return result as String;
  }

  /// Releases HTTP client resources.
  void dispose() {
    if (!_disposed) {
      _httpClient.close();
      _disposed = true;
    }
  }
}
