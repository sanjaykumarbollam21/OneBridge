/// Local and Hub TTS player for Beru Mobile backed by Android TextToSpeech & AudioTrack.
library;

import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class TTSPlayer {
  static const MethodChannel _nativeChannel = MethodChannel('com.onebridge.assistant/native');

  bool _isPlaying = false;
  bool get isPlaying => _isPlaying;

  /// Speaks text using Android's native TextToSpeech engine.
  Future<void> speakWithNativeTTS(String text) async {
    if (text.trim().isEmpty) return;
    _isPlaying = true;
    if (!kIsWeb && Platform.isAndroid) {
      try {
        await _nativeChannel.invokeMethod<bool>('speakTts', {'text': text});
      } catch (e) {
        debugPrint('[TTSPlayer] Native TTS failed: $e');
      }
    }
    _isPlaying = false;
  }

  /// Plays incoming raw 16 kHz PCM audio chunk from Beru Hub (for tts: "hub").
  Future<void> playAudioChunk(Uint8List chunk) async {
    if (chunk.isEmpty) return;
    _isPlaying = true;
    if (!kIsWeb && Platform.isAndroid) {
      try {
        await _nativeChannel.invokeMethod<bool>('playPcmChunk', {'chunk': chunk});
      } catch (e) {
        debugPrint('[TTSPlayer] AudioTrack playback failed: $e');
      }
    }
  }

  Future<void> stop() async {
    _isPlaying = false;
    if (!kIsWeb && Platform.isAndroid) {
      try {
        await _nativeChannel.invokeMethod('stopTts');
      } catch (_) {}
    }
  }
}
