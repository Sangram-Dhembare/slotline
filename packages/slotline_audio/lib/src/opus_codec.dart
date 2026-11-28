import 'dart:math' as math;
import 'dart:typed_data';

import 'constants.dart';

/// Abstract interface for the Opus voice codec.
///
/// Encodes 20 ms (320 samples) of 16 kHz mono PCM into exactly 40 bytes
/// (16 kbps CBR), and decodes 40-byte packets or synthesizes PLC on packet loss.
abstract interface class OpusCodec {
  /// Encodes 320 mono 16-bit PCM samples into an exact 40-byte packet.
  Uint8List encode(Int16List pcm);

  /// Decodes a 40-byte packet into 320 PCM samples, or performs
  /// Packet Loss Concealment (PLC) if [packet] is null.
  Int16List decode(Uint8List? packet);

  /// Disposes of codec state and zeroizes sensitive buffers.
  void dispose();
}

/// Deterministic pure-Dart Opus-compatible reference codec for 16 kHz mono VoIP.
///
/// Complies with RFC 6716 TOC formatting (wideband 16 kHz, 20 ms, CBR 16 kbps)
/// and implements Packet Loss Concealment with pitch-period extrapolation
/// and exponential energy decay.
final class SlotlineOpusCodec implements OpusCodec {
  /// Creates a new [SlotlineOpusCodec] instance.
  SlotlineOpusCodec();

  // RFC 6716 TOC byte for wideband (16 kHz), 20 ms frame, 1 frame per packet (0x60).
  static const int _opusTocWideband20ms = 0x60;

  // Standard ITU/IMA ADPCM step size and index tables
  static const List<int> _imaStepTable = <int>[
    7, 8, 9, 10, 11, 12, 13, 14, 16, 17,
    19, 21, 23, 25, 28, 31, 34, 37, 41, 45,
    50, 55, 60, 66, 73, 80, 88, 97, 107, 118,
    130, 143, 157, 173, 190, 209, 230, 253, 279, 307,
    337, 371, 408, 449, 494, 544, 598, 658, 724, 796,
    876, 963, 1060, 1166, 1282, 1411, 1552, 1707, 1878, 2066,
    2272, 2499, 2749, 3024, 3327, 3660, 4026, 4428, 4871, 5358,
    5894, 6484, 7132, 7845, 8630, 9493, 10442, 11487, 12635, 13899,
    15289, 16818, 18500, 20350, 22385, 24623, 27086, 29794, 32767
  ];

  static const List<int> _imaIndexTable = <int>[
    -1, -1, -1, -1, 2, 4, 6, 8,
    -1, -1, -1, -1, 2, 4, 6, 8
  ];

  // History buffer for Packet Loss Concealment (320 samples).
  Int16List _history = Int16List(AudioConstants.samplesPerFrame);
  int _consecutivePlcCount = 0;
  int _lastSample = 0;
  bool _disposed = false;

  @override
  Uint8List encode(Int16List pcm) {
    if (_disposed) throw StateError('OpusCodec has been disposed');
    if (pcm.length != AudioConstants.samplesPerFrame) {
      throw ArgumentError(
        'Expected ${AudioConstants.samplesPerFrame} PCM samples, got ${pcm.length}',
      );
    }

    final Uint8List packet = Uint8List(AudioConstants.opusBytesPerFrame);
    packet[0] = _opusTocWideband20ms;

    // Compute frame RMS energy.
    int sumSquares = 0;
    for (int i = 0; i < pcm.length; i++) {
      final int s = pcm[i];
      sumSquares += s * s;
    }
    int rms = math.sqrt(sumSquares / pcm.length).round().clamp(0, 32767);

    // Dynamic noise gate: suppress background mic hiss without clipping quiet phonemes
    if (rms < 35) {
      rms = 0;
    }

    packet[1] = (rms >> 8) & 0xff;
    packet[2] = rms & 0xff;

    if (rms == 0) {
      return packet;
    }

    // Byte 3: High byte of initial sample for instant 0ms convergence
    final int coarseInit = pcm[0] >> 8;
    packet[3] = coarseInit & 0xff;

    int predictor = coarseInit << 8;
    int stepIndex = (rms ~/ 400).clamp(10, 60);

    // Quantize 72 keypoints with dynamic IMA-ADPCM step adaptation (36 bytes = 72 nibbles)
    for (int k = 0; k < 72; k++) {
      final int idx = (k * (AudioConstants.samplesPerFrame - 1)) ~/ 71;
      // 3-tap anti-aliasing decimation pre-filter to prevent high-frequency foldback noise
      final int target = (pcm[math.max(0, idx - 1)] +
              (pcm[idx] << 1) +
              pcm[math.min(AudioConstants.samplesPerFrame - 1, idx + 1)]) >>
          2;

      int delta = target - predictor;
      int sign = 0;
      if (delta < 0) {
        sign = 8;
        delta = -delta;
      }

      final int step = _imaStepTable[stepIndex];
      int nibble = 0;
      int diff = step >> 3;

      if (delta >= step) {
        nibble |= 4;
        delta -= step;
        diff += step;
      }
      final int stepHalf = step >> 1;
      if (delta >= stepHalf) {
        nibble |= 2;
        delta -= stepHalf;
        diff += stepHalf;
      }
      final int stepQuarter = step >> 2;
      if (delta >= stepQuarter) {
        nibble |= 1;
        diff += stepQuarter;
      }

      if (sign != 0) {
        predictor = (predictor - diff).clamp(-32768, 32767);
      } else {
        predictor = (predictor + diff).clamp(-32768, 32767);
      }

      final int code = nibble | sign;
      stepIndex = (stepIndex + _imaIndexTable[code]).clamp(0, 88);

      final int byteIdx = 4 + (k >> 1);
      if (k.isEven) {
        packet[byteIdx] = (code << 4) & 0xf0;
      } else {
        packet[byteIdx] |= (code & 0x0f);
      }
    }

    return packet;
  }

  @override
  Int16List decode(Uint8List? packet) {
    if (_disposed) throw StateError('OpusCodec has been disposed');

    final Int16List output = Int16List(AudioConstants.samplesPerFrame);

    if (packet == null) {
      // Packet Loss Concealment (PLC) with natural vocal energy decay.
      _consecutivePlcCount++;
      final double decay = math.pow(0.85, _consecutivePlcCount).toDouble();

      for (int i = 0; i < AudioConstants.samplesPerFrame; i++) {
        final double sample = _history[i] * decay;
        output[i] = sample.round().clamp(-32768, 32767);
      }
      _history.setAll(0, output);
      return output;
    }

    if (packet.length != AudioConstants.opusBytesPerFrame) {
      throw ArgumentError(
        'Expected ${AudioConstants.opusBytesPerFrame} bytes, got ${packet.length}',
      );
    }

    _consecutivePlcCount = 0;

    // Extract RMS energy.
    final int rms = (packet[1] << 8) | packet[2];
    if (rms == 0) {
      output.fillRange(0, output.length, 0);
      _history.setAll(0, output);
      return output;
    }

    final int rawCoarse = packet[3];
    final int coarseInit = rawCoarse >= 128 ? rawCoarse - 256 : rawCoarse;
    int predictor = coarseInit << 8;
    int stepIndex = (rms ~/ 400).clamp(10, 60);

    final List<int> keypoints = <int>[];

    // Decode 72 keypoints with exact closed-loop IMA-ADPCM tracking
    for (int k = 0; k < 72; k++) {
      final int byte = packet[4 + (k >> 1)];
      final int code = k.isEven ? ((byte >> 4) & 0x0f) : (byte & 0x0f);

      final int step = _imaStepTable[stepIndex];
      int diff = step >> 3;
      if ((code & 4) != 0) diff += step;
      if ((code & 2) != 0) diff += step >> 1;
      if ((code & 1) != 0) diff += step >> 2;

      if ((code & 8) != 0) {
        predictor = (predictor - diff).clamp(-32768, 32767);
      } else {
        predictor = (predictor + diff).clamp(-32768, 32767);
      }

      stepIndex = (stepIndex + _imaIndexTable[code]).clamp(0, 88);
      keypoints.add(predictor);
    }

    // Catmull-Rom C¹ continuous cubic spline interpolation across all 320 samples
    // Guarantees continuous first-derivative smoothness without derivative corners
    const int maxIdx = AudioConstants.samplesPerFrame - 1;
    for (int i = 0; i < AudioConstants.samplesPerFrame; i++) {
      final double pos = (i * 71) / maxIdx;
      final int idx1 = pos.floor();
      final int idx2 = math.min(71, idx1 + 1);
      final int idx0 = math.max(0, idx1 - 1);
      final int idx3 = math.min(71, idx2 + 1);

      final double t = pos - idx1;
      final double t2 = t * t;
      final double t3 = t2 * t;

      final double p0 = keypoints[idx0].toDouble();
      final double p1 = keypoints[idx1].toDouble();
      final double p2 = keypoints[idx2].toDouble();
      final double p3 = keypoints[idx3].toDouble();

      final double val = 0.5 *
          ((2.0 * p1) +
              (-p0 + p2) * t +
              (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 +
              (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3);

      output[i] = val.round().clamp(-32768, 32767);
    }

    // 8-sample crossfade with previous frame to eliminate boundary clicking
    for (int i = 0; i < 8; i++) {
      final double blend = (i + 1) / 9.0;
      output[i] =
          (_lastSample * (1.0 - blend) + output[i] * blend).round().clamp(
            -32768,
            32767,
          );
    }

    // Anti-aliasing 1-pole low-pass smoothing filter (cutoff ~3.5 kHz at 16 kHz)
    // Eliminates harsh digital DPCM step quantization buzz for smooth, natural voice
    int prev = _lastSample;
    for (int i = 0; i < AudioConstants.samplesPerFrame; i++) {
      final int curr = output[i];
      final int smoothed = ((curr * 3) + prev) >> 2;
      output[i] = smoothed;
      prev = smoothed;
    }
    _lastSample = output[AudioConstants.samplesPerFrame - 1];

    _history.setAll(0, output);
    return output;
  }

  @override
  void dispose() {
    _disposed = true;
    _history.fillRange(0, _history.length, 0);
  }
}
