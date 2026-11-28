/// Slotline audio stack constants as defined in PROTOCOL.md and FLUTTER_APP.md.
abstract final class AudioConstants {
  /// Sampling rate in Hz: 16 kHz mono.
  static const int sampleRateHz = 16000;

  /// Frame duration in milliseconds: 20 ms.
  static const int frameDurationMs = 20;

  /// Mono PCM samples per 20 ms frame (16000 * 0.020 = 320).
  static const int samplesPerFrame = 320;

  /// 16-bit signed PCM bytes per frame (320 * 2 = 640).
  static const int bytesPerFramePcm = 640;

  /// Opus hard CBR packet size at 16 kbps (16000 * 0.020 / 8 = 40).
  static const int opusBytesPerFrame = 40;

  /// Default number of frames per audio batch (10 frames = 200 ms).
  static const int defaultFramesPerBatch = 10;

  /// Minimum allowed frames per audio batch.
  static const int minFramesPerBatch = 1;

  /// Maximum allowed frames per audio batch.
  static const int maxFramesPerBatch = 20;

  /// Redundant frame count when redundancy flag (bit 0) is active (10 frames = 200 ms full prior batch redundancy).
  static const int redundantFrameCount = 10;

  /// Initial target playout depth for the adaptive jitter buffer in ms (200 ms = 10 frames = 1 batch).
  static const int jitterBufferInitialTargetMs = 200;

  /// Minimum allowable target playout depth in ms.
  static const int jitterBufferMinTargetMs = 80;

  /// Maximum allowable target playout depth in ms.
  static const int jitterBufferMaxTargetMs = 1200;

  /// Step size for target depth adaptation in ms.
  static const int jitterBufferAdaptStepMs = 20;

  /// Maximum in-flight audio send batches before dropping on backpressure.
  static const int maxInFlightAudioSends = 16;
}
