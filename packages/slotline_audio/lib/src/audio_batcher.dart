import 'dart:async';
import 'dart:typed_data';

import 'package:slotline_protocol/slotline_protocol.dart';

import 'constants.dart';
import 'opus_codec.dart';

/// Performance and state metrics for the audio batcher.
final class AudioBatcherStats {
  /// Creates an immutable [AudioBatcherStats] snapshot.
  const AudioBatcherStats({
    required this.batchesProduced,
    required this.batchesDroppedBackpressure,
    required this.inFlightSends,
    required this.totalFramesEncoded,
  });

  /// Total number of audio batches successfully produced.
  final int batchesProduced;

  /// Total number of batches dropped due to HTTP client send backpressure.
  final int batchesDroppedBackpressure;

  /// Current number of in-flight transaction sends.
  final int inFlightSends;

  /// Total number of individual PCM frames encoded into batches.
  final int totalFramesEncoded;
}

/// Accumulates 20 ms audio frames into batches (default 200 ms / 10 frames),
/// applies optional redundant frames, and enforces backpressure bounds.
final class AudioBatcher {
  /// Creates an [AudioBatcher] using the provided [codec].
  AudioBatcher({
    required this.codec,
    this.framesPerBatch = AudioConstants.defaultFramesPerBatch,
    this.enableRedundancy = false,
    this.maxInFlightSends = AudioConstants.maxInFlightAudioSends,
  }) {
    if (framesPerBatch < AudioConstants.minFramesPerBatch ||
        framesPerBatch > AudioConstants.maxFramesPerBatch) {
      throw ArgumentError(
        'framesPerBatch must be between ${AudioConstants.minFramesPerBatch} and '
        '${AudioConstants.maxFramesPerBatch}, got $framesPerBatch',
      );
    }
  }

  /// Opus voice codec used to compress 20 ms PCM frames to 40 bytes.
  final OpusCodec codec;

  /// Number of 20 ms frames per batch.
  final int framesPerBatch;

  /// Whether to include the last 2 frames from the prior batch as redundancy.
  final bool enableRedundancy;

  /// Maximum allowed concurrent in-flight sends before dropping batches.
  final int maxInFlightSends;

  final StreamController<AudioBatch> _batchController =
      StreamController<AudioBatch>.broadcast();

  final List<Uint8List> _currentBatchFrames = <Uint8List>[];
  final List<Uint8List> _previousTrailingFrames = <Uint8List>[];

  int _inFlightSends = 0;
  int _batchesProduced = 0;
  int _batchesDroppedBackpressure = 0;
  int _totalFramesEncoded = 0;
  bool _disposed = false;

  /// Stream of ready audio batches.
  Stream<AudioBatch> get batches => _batchController.stream;

  /// Current operational statistics.
  AudioBatcherStats get stats => AudioBatcherStats(
    batchesProduced: _batchesProduced,
    batchesDroppedBackpressure: _batchesDroppedBackpressure,
    inFlightSends: _inFlightSends,
    totalFramesEncoded: _totalFramesEncoded,
  );

  /// Ingests one 20 ms PCM frame (320 samples) from the audio capture stream.
  void addFrame(Int16List pcm) {
    if (_disposed) throw StateError('AudioBatcher has been disposed');

    final Uint8List encodedFrame = codec.encode(pcm);
    _totalFramesEncoded++;
    _currentBatchFrames.add(encodedFrame);

    if (_currentBatchFrames.length >= framesPerBatch) {
      _finalizeBatch();
    }
  }

  /// Completes a partial batch with silence so sequence timing stays fixed.
  void flush() {
    if (_disposed) throw StateError('AudioBatcher has been disposed');
    if (_currentBatchFrames.isEmpty) return;

    final silence = Int16List(AudioConstants.samplesPerFrame);
    while (_currentBatchFrames.isNotEmpty &&
        _currentBatchFrames.length < framesPerBatch) {
      addFrame(silence);
    }
  }

  /// Notifies the batcher that a send operation has begun.
  void notifySendStarted() {
    _inFlightSends++;
  }

  /// Notifies the batcher that a send operation has completed or failed.
  void notifySendFinished() {
    if (_inFlightSends > 0) {
      _inFlightSends--;
    }
  }

  void _finalizeBatch() {
    // Check backpressure condition: if in-flight sends > maxInFlightSends, drop batch.
    if (_inFlightSends > maxInFlightSends) {
      _batchesDroppedBackpressure++;
      _currentBatchFrames.clear();
      return;
    }

    final List<AudioFrame> batchFrames = <AudioFrame>[];
    final bool isRedundant =
        enableRedundancy &&
        _previousTrailingFrames.length >= AudioConstants.redundantFrameCount;

    if (isRedundant) {
      for (final Uint8List frame in _previousTrailingFrames) {
        batchFrames.add(AudioFrame(frame));
      }
    }

    for (final Uint8List frame in _currentBatchFrames) {
      batchFrames.add(AudioFrame(frame));
    }

    // Save the last 2 frames for next batch redundancy.
    _previousTrailingFrames.clear();
    if (_currentBatchFrames.length >= AudioConstants.redundantFrameCount) {
      _previousTrailingFrames.addAll(
        _currentBatchFrames.sublist(
          _currentBatchFrames.length - AudioConstants.redundantFrameCount,
        ),
      );
    }

    _currentBatchFrames.clear();
    _batchesProduced++;

    final AudioBatch batch = AudioBatch(
      isRedundant: isRedundant,
      frames: batchFrames,
    );

    if (!_batchController.isClosed) {
      _batchController.add(batch);
    }
  }

  /// Disposes resources and closes streams.
  Future<void> dispose() async {
    _disposed = true;
    _currentBatchFrames.clear();
    _previousTrailingFrames.clear();
    await _batchController.close();
  }
}
