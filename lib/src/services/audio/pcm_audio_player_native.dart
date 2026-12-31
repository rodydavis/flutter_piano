import 'package:dart_melty_soundfont/array_int16.dart';
import 'package:flutter_pcm_sound/flutter_pcm_sound.dart';

import 'pcm_audio_player.dart';

PcmAudioPlayer getPcmAudioPlayer() => NativePcmAudioPlayer();

class NativePcmAudioPlayer implements PcmAudioPlayer {
  bool _isStarted = false;

  @override
  Future<void> setup({required int sampleRate, required int channelCount}) async {
    await FlutterPcmSound.setLogLevel(LogLevel.standard);
    await FlutterPcmSound.setFeedThreshold(1024);
    await FlutterPcmSound.setup(
      sampleRate: sampleRate,
      channelCount: channelCount,
    );
  }

  @override
  Future<void> play() async {
    if (_isStarted) return;
    _isStarted = true;
    FlutterPcmSound.start();
  }

  @override
  Future<void> pause() async {
    // Unsupported natively
  }

  @override
  Future<void> release() {
    _isStarted = false;
    return FlutterPcmSound.release();
  }

  @override
  void setFeedCallback(void Function(int frames) onFeed) {
    FlutterPcmSound.setFeedCallback(onFeed);
  }

  @override
  Future<void> feed(ArrayInt16 buffer) async {
    await FlutterPcmSound.feed(PcmArrayInt16(bytes: buffer.bytes));
  }
}
