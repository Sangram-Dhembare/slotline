import 'dart:convert';
import 'dart:typed_data';

/// Protocol wire version.
const int protoVersion = 1;

/// Instruction tags.
const int tagRing = 1;
const int tagAnswer = 2;
const int tagAudio = 3;
const int tagHangup = 4;

/// Length of random call identifier in bytes.
const int callIdLen = 8;

/// Cryptographic suites.
const int suiteX25519 = 1;
const int suiteX25519MlKem512 = 2;
const int suiteX25519MlKem768 = 3;

/// Key encapsulation ciphertext lengths by suite.
const int kemCtLenSuite1 = 0;
const int kemCtLenSuite2 = 768;
const int kemCtLenSuite3 = 1088;

/// Fixed message body lengths.
const int ringBodyLenSuite1 = 130;
const int ringBodyLenSuite2 = 898;
const int ringBodyLenSuite3 = 1218;
const int answerBodyLen = 161;
const int hangupBodyLen = 1;

/// Audio constraints.
const int minFramesPerBatch = 1;
const int maxFramesPerBatch = 20;
const int minSealedBytes = 17;
const int maxSealedBytes = 1000;
const int replayWindowSize = 128;

/// Protocol timeouts.
const Duration ringTimeout = Duration(seconds: 30);
const Duration handshakeTimeout = Duration(seconds: 5);
const Duration audioSilenceWarn = Duration(seconds: 5);
const Duration audioSilenceEnd = Duration(seconds: 20);
const Duration blockhashRefresh = Duration(seconds: 10);

/// Centralized domain-separation labels (SEC-16).
///
/// Centralized in one place; never inline strings.
abstract final class DomainLabels {
  static const String inbox = 'slotline/inbox/v1';
  static const String stream = 'slotline/stream/v1';
  static const String ring = 'slotline/ring/v1';
  static const String answer = 'slotline/answer/v1';
  static const String contact = 'slotline/contact/v1';
  static const String transcript = 'slotline/v1/transcript';
  static const String kAb = 'slotline/v1/k_ab';
  static const String kBa = 'slotline/v1/k_ba';
  static const String confirm = 'slotline/v1/confirm';
  static const String answerConfirm = 'slotline/v1/answer';
  static const String broadcast = 'slotline/broadcast/v1';

  static final Uint8List inboxBytes = Uint8List.fromList(ascii.encode(inbox));
  static final Uint8List streamBytes = Uint8List.fromList(ascii.encode(stream));
  static final Uint8List ringBytes = Uint8List.fromList(ascii.encode(ring));
  static final Uint8List answerBytes = Uint8List.fromList(ascii.encode(answer));
  static final Uint8List contactBytes = Uint8List.fromList(
    ascii.encode(contact),
  );
  static final Uint8List transcriptBytes = Uint8List.fromList(
    ascii.encode(transcript),
  );
  static final Uint8List kAbBytes = Uint8List.fromList(ascii.encode(kAb));
  static final Uint8List kBaBytes = Uint8List.fromList(ascii.encode(kBa));
  static final Uint8List confirmBytes = Uint8List.fromList(
    ascii.encode(confirm),
  );
  static final Uint8List answerConfirmBytes = Uint8List.fromList(
    ascii.encode(answerConfirm),
  );
  static final Uint8List broadcastBytes = Uint8List.fromList(
    ascii.encode(broadcast),
  );
}
