/// Voice client streaming audio frames and receiving responses from OneBridge Hub (/voice)
/// Uses short-lived single-use ticket authentication (POST /auth/ticket -> ?ticket=...).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'package:web_socket_channel/web_socket_channel.dart';
import 'audio_capture.dart';
import 'tts_player.dart';

typedef TranscriptCallback = void Function(String text, bool isFinal);
typedef StateChangeCallback = void Function(String state);
typedef ReplyCallback = void Function(String text, bool expectReply, String action);

class BeruVoiceClient {
  final String hubBaseUrl;
  final String deviceToken;
  final AudioCapture audioCapture;
  final TTSPlayer ttsPlayer;
  final int echoCooldownMs;
  final int Function() _nowMs;

  TranscriptCallback? onTranscript;
  StateChangeCallback? onStateChange;
  ReplyCallback? onReply;

  StreamSubscription? _audioSubscription;
  StreamSubscription? _wsSubscription;
  WebSocketChannel? _channel;
  bool _inSession = false;
  bool _isStarting = false;
  bool _cancelRequested = false;
  bool _endRequested = false;
  int _duckUntilMs = 0;

  BeruVoiceClient({
    required this.hubBaseUrl,
    required this.deviceToken,
    required this.audioCapture,
    required this.ttsPlayer,
    this.echoCooldownMs = 450,
    int Function()? nowMsFn,
  }) : _nowMs = nowMsFn ?? (() => DateTime.now().millisecondsSinceEpoch);

  bool get inSession => _inSession;
  bool get isStarting => _isStarting;
  bool get isBusy => _inSession || _isStarting;

  bool isMicDucked() {
    if (ttsPlayer.isPlaying) return true;
    return _nowMs() < _duckUntilMs;
  }

  void attachAudioStreamForTest() {
    _audioSubscription?.cancel();
    _audioSubscription = audioCapture.audioStream.listen((pcmChunk) {
      if (_inSession && !isMicDucked()) {
        _sendWsBytes(Uint8List.fromList(pcmChunk));
      }
    });
  }

  void setSessionActiveForTest(bool active) {
    _inSession = active;
  }

  static String normalizeLanguageHint(String language) {
    final clean = language.trim().toLowerCase();
    return (clean == 'en' || clean == 'hi' || clean == 'te') ? clean : 'auto';
  }

  static Map<String, dynamic> buildVoiceStartPayload({
    String mode = 'push_to_talk',
    String tts = 'client',
    String language = 'auto',
  }) {
    return {
      'type': 'voice_start',
      'mode': mode,
      'tts': tts,
      'language': normalizeLanguageHint(language),
    };
  }

  void updateSpeechLanguage(String language) {
    if (_inSession && _channel != null) {
      _sendWsText(jsonEncode({
        'type': 'set_language',
        'language': normalizeLanguageHint(language),
      }));
    }
  }

  /// Acquires a single-use 30s ticket and opens /voice WebSocket session.
  Future<void> startVoiceSession({
    String mode = 'push_to_talk',
    String tts = 'client',
    String language = 'auto',
  }) async {
    if (_inSession || _isStarting) return;
    if (hubBaseUrl.trim().isEmpty || deviceToken.trim().isEmpty) {
      onStateChange?.call('error: Connect and pair with Hub first.');
      return;
    }

    _isStarting = true;
    _cancelRequested = false;
    _endRequested = false;
    onStateChange?.call('connecting');

    try {
      final ticketRes = await http
          .post(
            Uri.parse('$hubBaseUrl/auth/ticket'),
            headers: {
              'Authorization': 'Bearer $deviceToken',
              'Content-Type': 'application/json',
            },
          )
          .timeout(const Duration(seconds: 5));

      if (_cancelRequested || _endRequested) {
        await _cleanupAbortedStart();
        return;
      }

      if (ticketRes.statusCode != 200) {
        _isStarting = false;
        _inSession = false;
        onStateChange?.call('error: Ticket denied (${ticketRes.statusCode})');
        return;
      }

      final ticket = (jsonDecode(ticketRes.body)['ticket'] ?? '').toString();
      if (ticket.isEmpty) {
        _isStarting = false;
        _inSession = false;
        onStateChange?.call('error: Empty voice authentication ticket.');
        return;
      }

      final wsBase = hubBaseUrl
          .replaceFirst(RegExp(r'^https://'), 'wss://')
          .replaceFirst(RegExp(r'^http://'), 'ws://');
      final uri = Uri.parse('$wsBase/voice?ticket=$ticket&protocol_version=2.0');

      final sock = WebSocketChannel.connect(uri);
      _channel = sock;
      await sock.ready.timeout(const Duration(seconds: 5));

      if (_cancelRequested || _endRequested) {
        await _cleanupAbortedStart();
        return;
      }

      _wsSubscription = sock.stream.listen(
        handleIncomingMessage,
        onError: (_) {
          _isStarting = false;
          _inSession = false;
          audioCapture.stopRecording();
          _audioSubscription?.cancel();
          onStateChange?.call('error: Voice stream disconnected.');
        },
        onDone: () {
          _isStarting = false;
          if (_inSession) {
            _inSession = false;
            audioCapture.stopRecording();
            _audioSubscription?.cancel();
            onStateChange?.call('idle');
          }
        },
      );

      await _audioSubscription?.cancel();
      _audioSubscription = audioCapture.audioStream.listen((pcmChunk) {
        if (_inSession && !isMicDucked()) {
          _sendWsBytes(Uint8List.fromList(pcmChunk));
        }
      });

      final started = await audioCapture.startRecording();
      if (_cancelRequested || _endRequested) {
        await _cleanupAbortedStart();
        return;
      }
      if (!started) {
        _isStarting = false;
        _inSession = false;
        await _audioSubscription?.cancel();
        await _wsSubscription?.cancel();
        await _channel?.sink.close();
        _channel = null;
        onStateChange?.call('error: Microphone permission missing or unavailable');
        return;
      }

      _isStarting = false;
      _inSession = true;
      _sendWsText(jsonEncode(buildVoiceStartPayload(
        mode: mode,
        tts: tts,
        language: language,
      )));
    } catch (e) {
      if (_cancelRequested || _endRequested) {
        await _cleanupAbortedStart();
        return;
      }
      _isStarting = false;
      _inSession = false;
      await audioCapture.stopRecording();
      await _audioSubscription?.cancel();
      await _wsSubscription?.cancel();
      await _channel?.sink.close();
      _channel = null;
      onStateChange?.call('error: Voice connection failed.');
    }
  }

  Future<void> _cleanupAbortedStart() async {
    _isStarting = false;
    _inSession = false;
    _cancelRequested = false;
    _endRequested = false;
    await audioCapture.stopRecording();
    await _audioSubscription?.cancel();
    await _wsSubscription?.cancel();
    try {
      await _channel?.sink.close();
    } catch (_) {}
    _channel = null;
    onStateChange?.call('idle');
  }

  void handleIncomingMessage(dynamic message) async {
    if (message is String) {
      final data = jsonDecode(message) as Map<String, dynamic>;
      final type = data['type'];

      if (type == 'listening') {
        if (_inSession && !audioCapture.isRecording) {
          await audioCapture.startRecording();
        }
        onStateChange?.call('listening');
      } else if (type == 'partial_transcript') {
        onTranscript?.call((data['text'] ?? '').toString(), false);
      } else if (type == 'final_transcript') {
        onTranscript?.call((data['text'] ?? '').toString(), true);
      } else if (type == 'thinking') {
        if (audioCapture.isRecording) {
          await audioCapture.stopRecording();
        }
        onStateChange?.call('thinking');
      } else if (type == 'reply') {
        onStateChange?.call('speaking');
        final text = (data['text'] ?? '').toString();
        final speak = data['speak'] ?? true;
        final tts = (data['tts'] ?? 'client').toString();
        final expectReply = data['expect_reply'] == true;
        final action = (data['action'] ?? 'none').toString();

        onReply?.call(text, expectReply, action);

        if (speak == true && tts == 'client' && text.isNotEmpty) {
          await ttsPlayer.speakWithNativeTTS(text);
          if (echoCooldownMs > 0) {
            _duckUntilMs = _nowMs() + echoCooldownMs;
          }
        }

        if (expectReply) {
          onStateChange?.call('listening_reply');
        }
      } else if (type == 'done') {
        _isStarting = false;
        _inSession = false;
        await audioCapture.stopRecording();
        await _audioSubscription?.cancel();
        onStateChange?.call('idle');
        await _channel?.sink.close();
        _channel = null;
      } else if (type == 'error') {
        _isStarting = false;
        _inSession = false;
        await audioCapture.stopRecording();
        await _audioSubscription?.cancel();
        final errMsg = (data['message'] ?? '').toString().trim();
        onStateChange?.call(errMsg.isNotEmpty ? 'error: $errMsg' : 'error: Voice error');
        await _channel?.sink.close();
        _channel = null;
      }
    } else if (message is List<int>) {
      await ttsPlayer.playAudioChunk(Uint8List.fromList(message));
    }
  }

  void endSession() {
    audioCapture.stopRecording();
    if (_isStarting) {
      _endRequested = true;
      onStateChange?.call('idle');
      return;
    }
    if (_inSession) {
      _sendWsText(jsonEncode({'type': 'voice_end'}));
      onStateChange?.call('thinking');
    }
  }

  void cancelSession() {
    _cancelRequested = true;
    _isStarting = false;
    final wasActive = _inSession;
    _inSession = false;
    if (wasActive) {
      _sendWsText(jsonEncode({'type': 'voice_cancel'}));
    }
    audioCapture.stopRecording();
    ttsPlayer.stop();
    _audioSubscription?.cancel();
    _wsSubscription?.cancel();
    _channel?.sink.close();
    _channel = null;
    onStateChange?.call('idle');
  }

  void _sendWsText(String text) {
    _channel?.sink.add(text);
  }

  void _sendWsBytes(Uint8List bytes) {
    _channel?.sink.add(bytes);
  }
}
