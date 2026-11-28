import 'dart:typed_data';

import '../models/call_models.dart';

/// Abstract port for listening to incoming verified RINGs on the user's inbox address.
abstract interface class IncomingCalls {
  /// Stream of incoming RING notifications.
  Stream<IncomingRing> get rings;

  /// Starts listening to rings on the given user wallet public key inbox address.
  void listenToWallet(Uint8List userWalletPubkey);
}
