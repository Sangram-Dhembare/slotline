import 'dart:collection';
import 'dart:typed_data';

import 'constants.dart';

/// Performance and state metrics for the adaptive jitter buffer.
final class JitterStats {
  /// Creates an immutable [JitterStats] snapshot.
  const JitterStats({
    required this.targetDepthMs,
    required this.currentDepthMs,
    required this.framesReceived,
    required this.framesPlayed,
    required this.underruns,
    required this.framesDroppedLate,
    required this.duplicates,
    required this.outOfOrderBatches,
  });

  /// Target playout depth in milliseconds (80 ms to 400 ms).
  final int targetDepthMs;

  /// Current duration of buffered audio ready for playout in milliseconds.
  final int currentDepthMs;

  /// Total number of individual audio frames received.
  final int framesReceived;

  /// Total number of audio frames successfully popped for playback.
  final int framesPlayed;

  /// Total number of underrun events (missing frame at playout clock tick).
  final int underruns;

  /// Number of frames dropped because they arrived after their playout deadline.
  final int framesDroppedLate;

  /// Number of duplicate frames ignored.
  final int duplicates;

  /// Number of batches that arrived with out-of-order sequence numbers.
  final int outOfOrderBatches;
}

/// Abstract interface for the adaptive jitter buffer.
abstract interface class JitterBuffer {
  /// Pushes a newly received audio batch of [frames] with sequence number [seq].
  ///
  /// [arrivedAtMs] is the local arrival timestamp in milliseconds.
  /// If [redundant] is true, the first 2 frames are treated as copies of
  /// the last 2 frames of batch `seq - 1`.
  void push(
    int seq,
    List<Uint8List> frames, {
    required int arrivedAtMs,
    bool redundant = false,
  });

  /// Pops the next frame for immediate 20 ms playback.
  ///
  /// Returns `null` if the frame is missing or not yet buffered, signaling
  /// that Packet Loss Concealment (PLC) should be generated.
  Uint8List? popFrame();

  /// Returns current operational statistics.
  JitterStats get stats;
}

/// Adaptive jitter buffer implementation conforming to FLUTTER_APP.md section 8.
///
/// Features:
/// - Initial target playout depth: 150 ms (tunable 80..400 ms).
/// - Dynamic target depth adjustment on underruns (+20 ms).
/// - Dynamic target depth reduction (-20 ms) when depth remains high for > 10 s.
/// - Out-of-order reassembly and duplicate suppression.
/// - Late frame dropping.
/// - Redundant frame extraction (flags bit 0).
final class AdaptiveJitterBuffer implements JitterBuffer {
  /// Creates an [AdaptiveJitterBuffer] with optional initial target depth.
  AdaptiveJitterBuffer({
    this.framesPerBatch = AudioConstants.defaultFramesPerBatch,
    int initialTargetDepthMs = AudioConstants.jitterBufferInitialTargetMs,
  }) : _targetDepthMs = initialTargetDepthMs.clamp(
         AudioConstants.jitterBufferMinTargetMs,
         AudioConstants.jitterBufferMaxTargetMs,
       );

  /// Expected frames per standard batch.
  final int framesPerBatch;

  int _targetDepthMs;
  int _highestBatchSeqSeen = -1;
  int _playoutFrameIndex = -1;
  bool _prebuffering = true;
  int _lastPushTimestampMs = 0;

  final SplayTreeMap<int, Uint8List> _frameQueue =
      SplayTreeMap<int, Uint8List>();

  // Statistics counters
  int _framesReceived = 0;
  int _framesPlayed = 0;
  int _underruns = 0;
  int _framesDroppedLate = 0;
  int _duplicates = 0;
  int _outOfOrderBatches = 0;

  // Tracking excess depth for downwards target adaptation
  int _consecutiveExcessDepthTicks = 0;

  @override
  void push(
    int seq,
    List<Uint8List> frames, {
    required int arrivedAtMs,
    bool redundant = false,
  }) {
    if (frames.isEmpty) return;

    _lastPushTimestampMs = arrivedAtMs > 0
        ? arrivedAtMs
        : DateTime.now().millisecondsSinceEpoch;

    if (_highestBatchSeqSeen >= 0 && seq < _highestBatchSeqSeen) {
      _outOfOrderBatches++;
    } else if (seq > _highestBatchSeqSeen) {
      _highestBatchSeqSeen = seq;
    }

    int frameOffset = 0;
    if (redundant && frames.length > framesPerBatch) {
      // Dynamic full redundant recovery (e.g. 10 frames = full previous batch)
      final int redundantCount = frames.length - framesPerBatch;
      final int prevBase = (seq - 1) * framesPerBatch;
      final int prevStart = framesPerBatch - redundantCount;
      for (int r = 0; r < redundantCount; r++) {
        _insertFrame(prevBase + prevStart + r, frames[r]);
      }
      frameOffset = redundantCount;
    } else if (redundant && frames.length >= 2) {
      // Legacy 2-frame redundancy fallback
      final int prevBase = (seq - 1) * framesPerBatch;
      _insertFrame(prevBase + framesPerBatch - 2, frames[0]);
      _insertFrame(prevBase + framesPerBatch - 1, frames[1]);
      frameOffset = 2;
    }

    final int baseIndex = seq * framesPerBatch;
    for (int i = frameOffset; i < frames.length; i++) {
      final int frameGlobalIndex = baseIndex + (i - frameOffset);
      _insertFrame(frameGlobalIndex, frames[i]);
    }
  }

  void _insertFrame(int globalIndex, Uint8List frame) {
    _framesReceived++;

    if (!_prebuffering && globalIndex < _playoutFrameIndex) {
      _framesDroppedLate++;
      return;
    }

    if (_frameQueue.containsKey(globalIndex)) {
      _duplicates++;
      return;
    }

    _frameQueue[globalIndex] = frame;

    // Bound maximum buffer size to 500 frames (10,000 ms) so voice frames are never dropped
    while (_frameQueue.length > 500) {
      _frameQueue.remove(_frameQueue.firstKey());
      _framesDroppedLate++;
    }

    if (_playoutFrameIndex < 0 ||
        (_prebuffering && globalIndex < _playoutFrameIndex)) {
      _playoutFrameIndex = globalIndex;
    }
  }

  @override
  Uint8List? popFrame() {
    if (_frameQueue.isEmpty) {
      if (!_prebuffering) {
        _underruns++;
        _prebuffering = true;
        if (_targetDepthMs < AudioConstants.jitterBufferMaxTargetMs) {
          _targetDepthMs =
              (_targetDepthMs + AudioConstants.jitterBufferAdaptStepMs).clamp(
                AudioConstants.jitterBufferMinTargetMs,
                AudioConstants.jitterBufferMaxTargetMs,
              );
        }
      }
      return null;
    }

    if (_prebuffering) {
      final int now = DateTime.now().millisecondsSinceEpoch;
      final int timeSinceLastPush =
          _lastPushTimestampMs > 0 ? (now - _lastPushTimestampMs) : 0;

      // Calculate prebuffer threshold in frames based on target depth (default 50 frames = 1000 ms)
      final int targetFrames =
          (_targetDepthMs ~/ AudioConstants.frameDurationMs).clamp(4, 50);

      // Start playout if we collected enough frames OR if the speech burst finished (>800 ms since last packet)
      final bool bufferReady = _frameQueue.length >= targetFrames;
      final bool burstEnded =
          _frameQueue.length >= framesPerBatch && timeSinceLastPush >= 800;

      if (!bufferReady && !burstEnded) {
        return null;
      }
      _prebuffering = false;
    }

    // Try to pop the expected frame sequence index
    Uint8List? frame = _frameQueue.remove(_playoutFrameIndex);

    // If frame index drifted, re-anchor to the next available frame in queue
    if (frame == null) {
      final int oldestKey = _frameQueue.firstKey()!;
      frame = _frameQueue.remove(oldestKey)!;
      _playoutFrameIndex = oldestKey;
    }

    _framesPlayed++;
    _playoutFrameIndex++;
    _checkExcessDepth();
    return frame;
  }

  void _checkExcessDepth() {
    final int currentDepth =
        _frameQueue.length * AudioConstants.frameDurationMs;
    if (currentDepth > _targetDepthMs + 100) {
      _consecutiveExcessDepthTicks++;
      // 500 ticks * 20 ms = 10,000 ms (10 seconds).
      if (_consecutiveExcessDepthTicks >= 500) {
        _consecutiveExcessDepthTicks = 0;
        // Drop one frame to reduce latency and lower target depth by 20 ms.
        if (_frameQueue.isNotEmpty) {
          _frameQueue.remove(_frameQueue.firstKey());
        }
        if (_targetDepthMs > AudioConstants.jitterBufferMinTargetMs) {
          _targetDepthMs =
              (_targetDepthMs - AudioConstants.jitterBufferAdaptStepMs).clamp(
                AudioConstants.jitterBufferMinTargetMs,
                AudioConstants.jitterBufferMaxTargetMs,
              );
        }
      }
    } else {
      _consecutiveExcessDepthTicks = 0;
    }
  }

  @override
  JitterStats get stats => JitterStats(
    targetDepthMs: _targetDepthMs,
    currentDepthMs: _frameQueue.length * AudioConstants.frameDurationMs,
    framesReceived: _framesReceived,
    framesPlayed: _framesPlayed,
    underruns: _underruns,
    framesDroppedLate: _framesDroppedLate,
    duplicates: _duplicates,
    outOfOrderBatches: _outOfOrderBatches,
  );
}
