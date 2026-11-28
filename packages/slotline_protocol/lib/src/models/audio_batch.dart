import 'dart:typed_data';
import '../constants.dart';
import '../errors.dart';

/// Individual encoded audio frame within a batch.
final class AudioFrame {
  AudioFrame(this.opusPacket) {
    if (opusPacket.isEmpty) {
      throw const InvalidFrameLengthError(0);
    }
  }

  /// Opus encoded audio payload (typically 40 bytes for 20 ms at 16 kbps CBR).
  final Uint8List opusPacket;

  int get length => opusPacket.length;
}

/// Plaintext audio batch before AEAD sealing.
///
/// Wire layout: `flags[1] || n_frames[1] || n_frames x (len[1] || opus_packet[len])`
final class AudioBatch {
  AudioBatch({this.isRedundant = false, required List<AudioFrame> frames})
    : frames = List<AudioFrame>.unmodifiable(frames) {
    if (frames.length < minFramesPerBatch ||
        frames.length > maxFramesPerBatch) {
      throw InvalidFrameCountError(frames.length);
    }
  }

  /// Flag bit 0: indicates the first 2 frames are copies of the last 2 frames of seq-1.
  final bool isRedundant;

  /// Ordered list of audio frames (1 to 20).
  final List<AudioFrame> frames;

  /// Encodes this batch into raw plaintext bytes.
  Uint8List encode() {
    var totalLen = 2; // flags + n_frames
    for (final f in frames) {
      totalLen += 1 + f.length;
    }
    final out = Uint8List(totalLen);
    out[0] = isRedundant ? 0x01 : 0x00;
    out[1] = frames.length;
    var offset = 2;
    for (final f in frames) {
      out[offset++] = f.length;
      out.setRange(offset, offset + f.length, f.opusPacket);
      offset += f.length;
    }
    return out;
  }

  /// Decodes plaintext audio batch from raw bytes with strict checks.
  factory AudioBatch.decode(Uint8List bytes) {
    if (bytes.length < 2) {
      throw const TruncatedDataError('Audio batch header');
    }
    final flags = bytes[0];
    if ((flags & 0xFE) != 0) {
      throw InvalidReservedBitsError(flags);
    }
    final isRedundant = (flags & 0x01) != 0;
    final nFrames = bytes[1];
    if (nFrames < minFramesPerBatch || nFrames > maxFramesPerBatch) {
      throw InvalidFrameCountError(nFrames);
    }

    final frames = <AudioFrame>[];
    var offset = 2;
    for (var i = 0; i < nFrames; i++) {
      if (offset >= bytes.length) {
        throw TruncatedDataError('Audio frame $i length prefix');
      }
      final frameLen = bytes[offset++];
      if (frameLen == 0) {
        throw const InvalidFrameLengthError(0);
      }
      if (offset + frameLen > bytes.length) {
        throw TruncatedDataError('Audio frame $i payload');
      }
      final packet = Uint8List.sublistView(bytes, offset, offset + frameLen);
      offset += frameLen;
      frames.add(AudioFrame(packet));
    }

    if (offset < bytes.length) {
      throw TrailingBytesError(bytes.length - offset);
    }

    return AudioBatch(isRedundant: isRedundant, frames: frames);
  }
}
