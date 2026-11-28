import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:slotline_audio/slotline_audio.dart';

typedef _EncoderCreateNative =
    Pointer<Void> Function(Int32, Int32, Int32, Pointer<Int32>);
typedef _DecoderCreateNative =
    Pointer<Void> Function(Int32, Int32, Pointer<Int32>);
typedef _EncoderCtlNative =
    Int32 Function(Pointer<Void>, Int32, VarArgs<(Int32,)>);
typedef _EncoderDestroyNative = Void Function(Pointer<Void>);
typedef _DecoderDestroyNative = Void Function(Pointer<Void>);
typedef _EncodeNative =
    Int32 Function(Pointer<Void>, Pointer<Int16>, Int32, Pointer<Uint8>, Int32);
typedef _DecodeNative =
    Int32 Function(
      Pointer<Void>,
      Pointer<Uint8>,
      Int32,
      Pointer<Int16>,
      Int32,
      Int32,
    );

typedef _EncoderCreateDart =
    Pointer<Void> Function(int, int, int, Pointer<Int32>);
typedef _DecoderCreateDart = Pointer<Void> Function(int, int, Pointer<Int32>);
typedef _EncoderCtlDart = int Function(Pointer<Void>, int, int);
typedef _EncoderDestroyDart = void Function(Pointer<Void>);
typedef _DecoderDestroyDart = void Function(Pointer<Void>);
typedef _EncodeDart =
    int Function(Pointer<Void>, Pointer<Int16>, int, Pointer<Uint8>, int);
typedef _DecodeDart =
    int Function(Pointer<Void>, Pointer<Uint8>, int, Pointer<Int16>, int, int);

/// Native libopus implementation enforcing Slotline's 16 kbps CBR packets.
final class NativeOpusCodec implements OpusCodec {
  /// Creates an encoder and decoder from a loaded libopus [library].
  NativeOpusCodec(DynamicLibrary library) {
    _encoderCreate = library
        .lookup<NativeFunction<_EncoderCreateNative>>('opus_encoder_create')
        .asFunction<_EncoderCreateDart>();
    _decoderCreate = library
        .lookup<NativeFunction<_DecoderCreateNative>>('opus_decoder_create')
        .asFunction<_DecoderCreateDart>();
    _encoderCtl = library
        .lookup<NativeFunction<_EncoderCtlNative>>('opus_encoder_ctl')
        .asFunction<_EncoderCtlDart>();
    _encoderDestroy = library
        .lookup<NativeFunction<_EncoderDestroyNative>>('opus_encoder_destroy')
        .asFunction<_EncoderDestroyDart>();
    _decoderDestroy = library
        .lookup<NativeFunction<_DecoderDestroyNative>>('opus_decoder_destroy')
        .asFunction<_DecoderDestroyDart>();
    _encode = library
        .lookup<NativeFunction<_EncodeNative>>('opus_encode')
        .asFunction<_EncodeDart>();
    _decode = library
        .lookup<NativeFunction<_DecodeNative>>('opus_decode')
        .asFunction<_DecodeDart>();

    final Pointer<Int32> error = calloc<Int32>();
    Pointer<Void> encoder = nullptr;
    Pointer<Void> decoder = nullptr;
    try {
      encoder = _encoderCreate(_sampleRate, _channels, _applicationVoip, error);
      if (encoder == nullptr || error.value != _opusOk) {
        throw StateError('Opus encoder creation failed: ${error.value}');
      }

      _setEncoderControl(encoder, _setBitrateRequest, _bitrate);
      _setEncoderControl(encoder, _setVbrRequest, 0);
      _setEncoderControl(encoder, _setComplexityRequest, 5);
      _setEncoderControl(encoder, _setSignalRequest, _signalVoice);
      _setEncoderControl(encoder, _setInbandFecRequest, 1);
      _setEncoderControl(encoder, _setPacketLossPercRequest, 10);
      _setEncoderControl(encoder, _setDtxRequest, 0);

      error.value = _opusOk;
      decoder = _decoderCreate(_sampleRate, _channels, error);
      if (decoder == nullptr || error.value != _opusOk) {
        throw StateError('Opus decoder creation failed: ${error.value}');
      }
    } catch (_) {
      if (decoder != nullptr) _decoderDestroy(decoder);
      if (encoder != nullptr) _encoderDestroy(encoder);
      rethrow;
    } finally {
      calloc.free(error);
    }

    _encoder = encoder;
    _decoder = decoder;
    _inputPcm = calloc<Int16>(_samplesPerFrame);
    _encodedPacket = calloc<Uint8>(_bytesPerFrame);
    _decodeInput = calloc<Uint8>(_bytesPerFrame);
    _decodedPcm = calloc<Int16>(_samplesPerFrame);
  }

  static const int _sampleRate = 16000;
  static const int _channels = 1;
  static const int _samplesPerFrame = 320;
  static const int _bytesPerFrame = 40;
  static const int _bitrate = 16000;
  static const int _applicationVoip = 2048;
  static const int _opusOk = 0;
  static const int _setBitrateRequest = 4002;
  static const int _setVbrRequest = 4006;
  static const int _setComplexityRequest = 4010;
  static const int _setInbandFecRequest = 4012;
  static const int _setPacketLossPercRequest = 4014;
  static const int _setDtxRequest = 4016;
  static const int _setSignalRequest = 4024;
  static const int _signalVoice = 3001;

  late final _EncoderCreateDart _encoderCreate;
  late final _DecoderCreateDart _decoderCreate;
  late final _EncoderCtlDart _encoderCtl;
  late final _EncoderDestroyDart _encoderDestroy;
  late final _DecoderDestroyDart _decoderDestroy;
  late final _EncodeDart _encode;
  late final _DecodeDart _decode;
  late final Pointer<Void> _encoder;
  late final Pointer<Void> _decoder;
  late final Pointer<Int16> _inputPcm;
  late final Pointer<Uint8> _encodedPacket;
  late final Pointer<Uint8> _decodeInput;
  late final Pointer<Int16> _decodedPcm;

  bool _disposed = false;

  void _setEncoderControl(Pointer<Void> encoder, int request, int value) {
    final int result = _encoderCtl(encoder, request, value);
    if (result != _opusOk) {
      throw StateError('Opus encoder control $request failed: $result');
    }
  }

  @override
  Uint8List encode(Int16List pcm) {
    _checkNotDisposed();
    if (pcm.length != _samplesPerFrame) {
      throw ArgumentError(
        'Expected $_samplesPerFrame PCM samples, got ${pcm.length}',
      );
    }

    _inputPcm.asTypedList(_samplesPerFrame).setAll(0, pcm);
    final int bytesWritten = _encode(
      _encoder,
      _inputPcm,
      _samplesPerFrame,
      _encodedPacket,
      _bytesPerFrame,
    );

    final Uint8List result = Uint8List(_bytesPerFrame);
    if (bytesWritten > 0) {
      final int copyLen = bytesWritten > _bytesPerFrame
          ? _bytesPerFrame
          : bytesWritten;
      result.setRange(0, copyLen, _encodedPacket.asTypedList(_bytesPerFrame));
    }
    return result;
  }

  @override
  Int16List decode(Uint8List? packet) {
    _checkNotDisposed();

    final Pointer<Uint8> input;
    final int inputLength;
    if (packet == null || packet.isEmpty) {
      input = nullptr;
      inputLength = 0;
    } else {
      final int copyLen = packet.length > _bytesPerFrame
          ? _bytesPerFrame
          : packet.length;
      _decodeInput.asTypedList(_bytesPerFrame).fillRange(0, _bytesPerFrame, 0);
      _decodeInput.asTypedList(_bytesPerFrame).setRange(0, copyLen, packet);
      input = _decodeInput;
      inputLength = copyLen;
    }

    final int samplesDecoded = _decode(
      _decoder,
      input,
      inputLength,
      _decodedPcm,
      _samplesPerFrame,
      0,
    );

    final Int16List result = Int16List(_samplesPerFrame);
    if (samplesDecoded > 0) {
      final int copySamples = samplesDecoded > _samplesPerFrame
          ? _samplesPerFrame
          : samplesDecoded;
      result.setRange(
        0,
        copySamples,
        _decodedPcm.asTypedList(_samplesPerFrame),
      );
    }
    return result;
  }

  void _checkNotDisposed() {
    if (_disposed) throw StateError('OpusCodec has been disposed');
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _encoderDestroy(_encoder);
    _decoderDestroy(_decoder);
    calloc
      ..free(_inputPcm)
      ..free(_encodedPacket)
      ..free(_decodeInput)
      ..free(_decodedPcm);
  }
}
