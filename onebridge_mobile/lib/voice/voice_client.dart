/// Voice client streaming audio frames and receiving responses from Beru Hub (/voice)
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

  TranscriptCallback? onTranscript;
  StateChangeCallback? onStateChange;
  ReplyCallback? onReply;

  StreamSubscription? _audioSubscription;
  StreamSubscription? _wsSubscription;
  WebSocketChannel? _channel;
  bool _inSession = false;

  BeruVoiceClient({
    required this.hubBaseUrl,
    required this.deviceToken,
    required this.audioCapture,
    required this.ttsPlayer,
  });

  bool get inSession => _inSession;

  static Map<String, dynamic> buildVoiceStartPayload({
    String mode = 'push_to_talk',
    String tts = 'client',
    String language = 'auto',
  }) {
    final clean = language.trim().toLowerCase();
    final normLang = (clean == 'en' || clean == 'hi' || clean == 'te') ? clean : 'auto';
    return {
      'type': 'voice_start',
      'mode': mode,
      'tts': tts,
      'language': normLang,
    };
  }

  /// Acquires a single-use 30s ticket and opens /voice WebSocket session.
  Future<void> startVoiceSession({
    String mode = 'push_to_talk',
    String tts = 'client',
    String language = 'auto',
  }) async {
    _inSession = true;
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

      if (ticketRes.statusCode != 200) {
        _inSession = false;
        onStateChange?.call('error: Ticket denied (${ticketRes.statusCode})');
        return;
      }

      final ticket = (jsonDecode(ticketRes.body)['ticket'] ?? '').toString();
      final wsBase = hubBaseUrl
          .replaceFirst(RegExp(r'^https://'), 'wss://')
          .replaceFirst(RegExp(r'^http://'), 'ws://');
      final uri = Uri.parse('$wsBase/voice?ticket=$ticket&protocol_version=2.0');

      _channel = WebSocketChannel.connect(uri);
      await _channel!.ready.timeout(const Duration(seconds: 5));
      _wsSubscription = _channel!.stream.listen(
        handleIncomingMessage,
        onError: (_) {
          _inSession = false;
          audioCapture.stopRecording();
          _audioSubscription?.cancel();
          onStateChange?.call('error: Voice stream disconnected');
        },
        onDone: () {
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
        if (_inSession) {
          _sendWsBytes(Uint8List.fromList(pcmChunk));
        }
      });

      final started = await audioCapture.startRecording();
      if (!started) {
        _inSession = false;
        await _audioSubscription?.cancel();
        await _wsSubscription?.cancel();
        await _channel?.sink.close();
        onStateChange?.call('error: Microphone permission missing or unavailable');
        return;
      }

      _sendWsText(jsonEncode(buildVoiceStartPayload(
        mode: mode,
        tts: tts,
        language: language,
      )));
    } catch (e) {
      _inSession = false;
      await audioCapture.stopRecording();
      await _audioSubscription?.cancel();
      await _channel?.sink.close();
      onStateChange?.call('error: $e');
    }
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
        }

        if (expectReply) {
          onStateChange?.call('listening_reply');
        }
      } else if (type == 'done') {
        _inSession = false;
        await audioCapture.stopRecording();
        await _audioSubscription?.cancel();
        onStateChange?.call('idle');
        await _channel?.sink.close();
      } else if (type == 'error') {
        _inSession = false;
        await audioCapture.stopRecording();
        await _audioSubscription?.cancel();
        onStateChange?.call('error: ${data['message']}');
        await _channel?.sink.close();
      }
    } else if (message is List<int>) {
      await ttsPlayer.playAudioChunk(Uint8List.fromList(message));
    }
  }

  void endSession() {
    _sendWsText(jsonEncode({'type': 'voice_end'}));
    audioCapture.stopRecording();
  }

  void cancelSession() {
    _inSession = false;
    _sendWsText(jsonEncode({'type': 'voice_cancel'}));
    audioCapture.stopRecording();
    _audioSubscription?.cancel();
    _wsSubscription?.cancel();
    _channel?.sink.close();
    onStateChange?.call('idle');
  }

  void _sendWsText(String text) {
    _channel?.sink.add(text);
  }

  void _sendWsBytes(Uint8List bytes) {
    _channel?.sink.add(bytes);
  }
}
