import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'constants.dart';

/// Audio IO abstraction for 16 kHz mono 20 ms PCM audio capture and playback.
abstract interface class AudioIo {
  /// Stream of captured 16 kHz mono PCM frames (320 samples / 20 ms per frame).
  Stream<Int16List> get captureFrames;

  /// Starts the audio capture and playback subsystems.
  Future<void> start();

  /// Enqueues exactly one 20 ms PCM frame (320 samples) for playback.
  void playFrame(Int16List pcm);

  /// Stops audio capture and playback and frees hardware resources.
  Future<void> stop();
}

/// Generation mode for [SimulatedAudioIo].
enum SimulatedToneMode {
  /// Produces silence (all zero samples).
  silence,

  /// Produces a sinusoidal tone at the configured frequency.
  sine,

  /// Manual feeding only via [SimulatedAudioIo.pushCaptureFrame].
  manual,
}

/// In-memory simulated audio IO for tests, CLI tools, and headless verification.
final class SimulatedAudioIo implements AudioIo {
  /// Creates a simulated audio IO with the given tone mode and parameters.
  SimulatedAudioIo({
    this.mode = SimulatedToneMode.silence,
    this.toneFrequencyHz = 440.0,
    this.toneAmplitude = 10000,
  });

  /// Mode for synthetic audio generation.
  final SimulatedToneMode mode;

  /// Frequency in Hz when [mode] is [SimulatedToneMode.sine].
  final double toneFrequencyHz;

  /// Peak amplitude (-32768..32767) for synthetic sine waves.
  final int toneAmplitude;

  StreamController<Int16List> _captureController =
      StreamController<Int16List>.broadcast();

  final List<Int16List> _playedFrames = <Int16List>[];
  Timer? _timer;
  int _sampleIndex = 0;
  bool _running = false;

  /// Recorded list of played frames.
  List<Int16List> get playedFrames =>
      List<Int16List>.unmodifiable(_playedFrames);

  /// Number of frames played so far.
  int get playedFrameCount => _playedFrames.length;

  /// Whether the audio IO is currently running.
  bool get isRunning => _running;

  @override
  Stream<Int16List> get captureFrames => _captureController.stream;

  @override
  Future<void> start({
    Duration interval = const Duration(milliseconds: 20),
  }) async {
    if (_running) return;
    _running = true;

    if (_captureController.isClosed) {
      _captureController = StreamController<Int16List>.broadcast();
    }

    if (mode != SimulatedToneMode.manual) {
      _timer = Timer.periodic(interval, (_) => step());
    }
  }

  /// Generates and emits exactly one 20 ms frame (320 samples).
  Int16List step() {
    final Int16List frame = _generateFrame();
    if (!_captureController.isClosed) {
      _captureController.add(frame);
    }
    return frame;
  }

  /// Manually pushes a capture frame into the capture stream.
  void pushCaptureFrame(Int16List frame) {
    if (frame.length != AudioConstants.samplesPerFrame) {
      throw ArgumentError(
        'Frame must contain exactly ${AudioConstants.samplesPerFrame} samples, '
        'got ${frame.length}',
      );
    }
    if (!_captureController.isClosed) {
      _captureController.add(frame);
    }
  }

  @override
  void playFrame(Int16List pcm) {
    if (pcm.length != AudioConstants.samplesPerFrame) {
      throw ArgumentError(
        'Frame must contain exactly ${AudioConstants.samplesPerFrame} samples, '
        'got ${pcm.length}',
      );
    }
    _playedFrames.add(Int16List.fromList(pcm));
  }

  @override
  Future<void> stop() async {
    _running = false;
    _timer?.cancel();
    _timer = null;
    if (!_captureController.isClosed) {
      await _captureController.close();
    }
  }

  /// Clears recorded playback frames.
  void clearPlayedFrames() {
    _playedFrames.clear();
  }

  Int16List _generateFrame() {
    final Int16List samples = Int16List(AudioConstants.samplesPerFrame);
    switch (mode) {
      case SimulatedToneMode.silence:
      case SimulatedToneMode.manual:
        // Already all zeros
        break;
      case SimulatedToneMode.sine:
        final double twoPiFOverFs =
            2.0 * math.pi * toneFrequencyHz / AudioConstants.sampleRateHz;
        for (int i = 0; i < AudioConstants.samplesPerFrame; i++) {
          final double val =
              math.sin((_sampleIndex + i) * twoPiFOverFs) * toneAmplitude;
          samples[i] = val.clamp(-32768, 32767).toInt();
        }
        _sampleIndex += AudioConstants.samplesPerFrame;
        break;
    }
    return samples;
  }
}
