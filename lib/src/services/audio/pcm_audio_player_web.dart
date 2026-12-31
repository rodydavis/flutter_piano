import 'dart:js_interop';
import 'dart:typed_data';

import 'package:dart_melty_soundfont/array_int16.dart';
import 'package:web/web.dart' as web;

import 'pcm_audio_player.dart';

PcmAudioPlayer getPcmAudioPlayer() => WebPcmAudioPlayer();

class WebPcmAudioPlayer implements PcmAudioPlayer {
  static const int _blockSize = 1024;
  static const int _ringCapacity = 16384; // Power-of-two ring buffer

  web.AudioContext? _audioContext;
  web.ScriptProcessorNode? _scriptNode;
  void Function(int frames)? _onFeed;
  bool _isConnected = false;

  final Float32List _ringBuffer = Float32List(_ringCapacity);
  int _readIndex = 0;
  int _writeIndex = 0;
  int _availableSamples = 0;

  @override
  Future<void> setup({required int sampleRate, required int channelCount}) async {
    _audioContext =
        web.AudioContext(web.AudioContextOptions(sampleRate: sampleRate));
    _scriptNode =
        _audioContext!.createScriptProcessor(_blockSize, 0, channelCount);

    _scriptNode!.onaudioprocess = ((web.AudioProcessingEvent event) {
      final buffer = event.outputBuffer;
      final channelData = buffer.getChannelData(0);
      final int length = buffer.length;

      if (_availableSamples < length) {
        _onFeed?.call(_blockSize);
      }

      final Float32List dartList = channelData.toDart;
      final int mask = _ringCapacity - 1;
      for (int i = 0; i < length; i++) {
        if (_availableSamples > 0) {
          dartList[i] = _ringBuffer[_readIndex];
          _readIndex = (_readIndex + 1) & mask;
          _availableSamples--;
        } else {
          dartList[i] = 0.0;
        }
      }
    }.toJS);
  }

  @override
  Future<void> play() async {
    final ctx = _audioContext;
    if (ctx == null) return;
    if (ctx.state == 'suspended') {
      ctx.resume();
    }
    if (!_isConnected && _scriptNode != null) {
      _scriptNode!.connect(ctx.destination);
      _isConnected = true;
    }
  }

  @override
  Future<void> pause() async {
    if (_isConnected) {
      _scriptNode?.disconnect();
      _isConnected = false;
    }
    if (_audioContext?.state == 'running') {
      _audioContext!.suspend();
    }
  }

  @override
  Future<void> release() async {
    await pause();
    _readIndex = 0;
    _writeIndex = 0;
    _availableSamples = 0;
    _audioContext?.close();
  }

  @override
  void setFeedCallback(void Function(int frames) onFeed) {
    _onFeed = onFeed;
  }

  @override
  Future<void> feed(ArrayInt16 buffer) async {
    final int numShorts = buffer.bytes.lengthInBytes ~/ 2;
    final int mask = _ringCapacity - 1;
    for (var i = 0; i < numShorts; i++) {
      final int val = buffer.bytes.getInt16(i * 2, Endian.little);
      _ringBuffer[_writeIndex] = val / 32768.0;
      _writeIndex = (_writeIndex + 1) & mask;
      if (_availableSamples < _ringCapacity) {
        _availableSamples++;
      } else {
        // Ring full: advance read head to preserve most recent audio.
        _readIndex = (_readIndex + 1) & mask;
      }
    }
  }
}
