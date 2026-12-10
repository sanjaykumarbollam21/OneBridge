/// Audio capture module for 16 kHz 16-bit mono PCM stream backed by Android AudioRecord.
library;

import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class AudioCapture {
  static const MethodChannel _nativeChannel = MethodChannel('com.onebridge.assistant/native');
  static const EventChannel _audioChannel = EventChannel('com.onebridge.assistant/audio');

  final int sampleRate;
  final int channels;
  final int bitDepth;

  final StreamController<List<int>> _controller = StreamController<List<int>>.broadcast();
  StreamSubscription? _nativeSub;
  bool _isRecording = false;

  AudioCapture({
    this.sampleRate = 16000,
    this.channels = 1,
    this.bitDepth = 16,
  });

  Stream<List<int>> get audioStream => _controller.stream;
  bool get isRecording => _isRecording;

  Future<bool> startRecording() async {
    _isRecording = true;
    if (!kIsWeb && Platform.isAndroid) {
      try {
        await _nativeSub?.cancel();
        _nativeSub = _audioChannel.receiveBroadcastStream().listen(
          (chunk) {
            if (_isRecording && chunk is Uint8List) {
              _controller.add(chunk);
            } else if (_isRecording && chunk is List<int>) {
              _controller.add(chunk);
            }
          },
          onError: (e) => debugPrint('[AudioCapture] Stream error: $e'),
        );
        final started =
            await _nativeChannel.invokeMethod<bool>('startAudioCapture') ??
                false;
        if (!started) {
          _isRecording = false;
          await _nativeSub?.cancel();
          _nativeSub = null;
          return false;
        }
        return true;
      } on MissingPluginException {
        // Running inside unit/widget tests without Android embedding
        return true;
      } catch (e) {
        _isRecording = false;
        await _nativeSub?.cancel();
        _nativeSub = null;
        debugPrint('[AudioCapture] Failed to start native capture: $e');
        return false;
      }
    }
    return true;
  }

  /// Push raw PCM frame manually or in tests.
  void feedPcmData(List<int> pcmData) {
    if (_isRecording) {
      _controller.add(pcmData);
    }
  }

  Future<void> stopRecording() async {
    _isRecording = false;
    await _nativeSub?.cancel();
    _nativeSub = null;
    if (!kIsWeb && Platform.isAndroid) {
      try {
        await _nativeChannel.invokeMethod('stopAudioCapture');
      } catch (_) {}
    }
  }

  void dispose() {
    _nativeSub?.cancel();
    _controller.close();
  }
}
