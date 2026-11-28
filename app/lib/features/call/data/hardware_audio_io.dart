import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/services.dart';
import 'package:slotline_audio/slotline_audio.dart';

/// Hardware-backed audio IO implementation for mobile devices.
///
/// Communicates with native audio subsystems via platform channels:
/// - Control: [MethodChannel] `slotline/audio_control`
/// - Capture: [EventChannel] `slotline/audio_capture`
final class HardwareAudioIo implements AudioIo {
  /// Creates a hardware audio IO with optional mock channels for testing.
  HardwareAudioIo({MethodChannel? controlChannel, EventChannel? captureChannel})
    : _controlChannel =
          controlChannel ?? const MethodChannel('slotline/audio_control'),
      _captureChannel =
          captureChannel ?? const EventChannel('slotline/audio_capture');

  final MethodChannel _controlChannel;
  final EventChannel _captureChannel;

  StreamController<Int16List> _captureController =
      StreamController<Int16List>.broadcast();
  StreamSubscription<dynamic>? _nativeSubscription;
  bool _running = false;

  /// Whether the hardware audio IO is currently active.
  bool get isRunning => _running;

  /// Requests microphone recording permission from the operating system.
  static Future<bool> requestRecordAudioPermission() async {
    try {
      const channel = MethodChannel('slotline/audio_control');
      final granted = await channel.invokeMethod<bool>('requestPermission');
      return granted ?? false;
    } on PlatformException {
      return false;
    }
  }

  /// Checks if hardware audio is available on this platform.
  static Future<bool> isHardwareAvailable() async {
    try {
      const channel = MethodChannel('slotline/audio_control');
      final available = await channel.invokeMethod<bool>('isHardwareAvailable');
      return available ?? false;
    } on PlatformException {
      return false;
    }
  }

  @override
  Stream<Int16List> get captureFrames => _captureController.stream;

  @override
  Future<void> start() async {
    if (_running) return;

    if (_captureController.isClosed) {
      _captureController = StreamController<Int16List>.broadcast();
    }

    if (!await requestRecordAudioPermission()) {
      throw StateError('Microphone permission was not granted');
    }

    final StreamSubscription<dynamic> captureSubscription = _captureChannel
        .receiveBroadcastStream()
        .listen(_handleNativeCaptureFrame);

    var started = false;
    try {
      final nativeStarted = await _controlChannel.invokeMethod<bool>(
        'startAudio',
      );
      if (nativeStarted != true) {
        throw StateError('Native audio subsystem failed to start');
      }

      _nativeSubscription = captureSubscription;
      _running = true;
      started = true;
    } finally {
      if (!started) {
        await captureSubscription.cancel();
      }
    }
  }

  void _handleNativeCaptureFrame(dynamic event) {
    if (event is! Uint8List) return;
    final int sampleCount = event.lengthInBytes ~/ 2;
    if (sampleCount != AudioConstants.samplesPerFrame) return;

    // StandardMessageCodec events may have non-zero or unaligned offsetInBytes.
    // Copy into a freshly aligned buffer to prevent Offset alignment RangeErrors.
    final Uint8List aligned = Uint8List.fromList(event);
    final Int16List pcm = aligned.buffer.asInt16List();

    if (!_captureController.isClosed) {
      _captureController.add(pcm);
    }
  }

  @override
  void playFrame(Int16List pcm) {
    if (!_running) return;

    final Uint8List bytes = Uint8List.fromList(
      pcm.buffer.asUint8List(pcm.offsetInBytes, pcm.lengthInBytes),
    );

    // Unawaited asynchronous invocation to prevent blocking the audio playout tick.
    unawaited(
      _controlChannel.invokeMethod<void>('playFrame', <String, dynamic>{
        'data': bytes,
      }),
    );
  }

  @override
  Future<void> stop() async {
    _running = false;
    await _nativeSubscription?.cancel();
    _nativeSubscription = null;

    try {
      await _controlChannel.invokeMethod<void>('stopAudio');
    } on PlatformException {
      // Native audio subsystem stop failure ignored on teardown.
    }

    if (!_captureController.isClosed) {
      await _captureController.close();
    }
  }
}
