import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:beru_mobile/files/file_index.dart';

/// Bridges Flutter to Android native telephony, notification listener,
/// foreground service, quick settings panels, and system action channels.
class BeruNativeBridgeService {
  static const MethodChannel _permChannel = MethodChannel('com.beru.assistant/permissions');
  static const MethodChannel _nativeChannel = MethodChannel('com.beru.assistant/native');
  static const EventChannel _eventChannel = EventChannel('com.beru.assistant/events');

  final MobileFileIndex fileIndex;
  final bool forceAndroidChannelForTest;

  StreamSubscription? _eventSub;

  BeruNativeBridgeService({
    MobileFileIndex? fileIndex,
    this.forceAndroidChannelForTest = false,
  }) : fileIndex = fileIndex ?? MobileFileIndex();

  bool get _useAndroid => forceAndroidChannelForTest || (!kIsWeb && Platform.isAndroid);

  void listenEvents(void Function(Map<String, dynamic> event) onEvent) {
    if (!_useAndroid) return;
    _eventSub?.cancel();
    _eventSub = _eventChannel.receiveBroadcastStream().listen(
      (raw) {
        if (raw is Map) {
          onEvent(Map<String, dynamic>.from(raw));
        }
      },
      onError: (err) {
        debugPrint('[NativeBridge] Event stream error: $err');
      },
    );
  }

  void dispose() {
    _eventSub?.cancel();
  }

  Future<bool> requestPermissions() async {
    if (!_useAndroid) return true;
    try {
      final res = await _permChannel.invokeMethod<bool>('requestPermissions');
      return res ?? false;
    } catch (e) {
      debugPrint('[NativeBridge] requestPermissions error: $e');
      return false;
    }
  }

  Future<Map<String, bool>> checkPermissionStatus() async {
    if (!_useAndroid) {
      return {
        'microphone': true,
        'camera': true,
        'phone': true,
        'sms': true,
        'contacts': true,
        'notifications': true,
        'notification_listener': true,
      };
    }
    try {
      final raw = await _permChannel.invokeMapMethod<String, bool>('checkPermissionStatus');
      return raw ?? {};
    } catch (_) {
      return {};
    }
  }

  Future<void> openNotificationListenerSettings() async {
    if (!_useAndroid) return;
    await _permChannel.invokeMethod('openNotificationListenerSettings');
  }

  Future<void> openBatteryOptimizationSettings() async {
    if (!_useAndroid) return;
    await _permChannel.invokeMethod('openBatteryOptimizationSettings');
  }

  Future<void> startForegroundService() async {
    if (!_useAndroid) return;
    try {
      await _nativeChannel.invokeMethod('startForegroundService');
    } catch (e) {
      debugPrint('[NativeBridge] startForegroundService failed: $e');
    }
  }

  Future<bool> openUrl(String url) async {
    if (!_useAndroid) return true;
    try {
      return (await _nativeChannel.invokeMethod<bool>('openUrl', {'url': url})) ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> replyToNotification(String notificationId, String replyText) async {
    if (!_useAndroid) return false;
    return (await _nativeChannel.invokeMethod<bool>('replyToNotification', {
          'notification_id': notificationId,
          'reply_text': replyText,
        })) ??
        false;
  }

  Future<bool> dismissNotification(String notificationId) async {
    if (!_useAndroid) return false;
    return (await _nativeChannel.invokeMethod<bool>('dismissNotification', {
          'notification_id': notificationId,
        })) ??
        false;
  }

  Future<bool> clearNotifications() async {
    if (!_useAndroid) return false;
    return (await _nativeChannel.invokeMethod<bool>('clearNotifications')) ?? false;
  }

  Future<Map<String, dynamic>> executeSkillAction(String action, Map<String, dynamic> params) async {
    if (!_useAndroid) {
      if (action == 'make_call') {
        final dialOnly = params['dial_only'] == true;
        return {
          'status': 'ok',
          'result': {
            'called': !dialOnly,
            'dialer_only': dialOnly,
            'status': dialOnly ? 'opened_ui' : 'done',
          }
        };
      }
      if (action == 'send_whatsapp' || action == 'send_message') {
        return {'status': 'ok', 'result': {'opened_whatsapp': true}};
      }
      if (action == 'quick_settings') {
        final setting = (params['setting'] ?? '').toString();
        return {'status': 'ok', 'result': {'status_text': 'opened panel', 'setting': setting}};
      }
      return {'status': 'ok', 'result': {'simulated': true, 'action': action}};
    }

    try {
      switch (action) {
        case 'ping':
          return {'status': 'ok', 'result': {'pong': true, 'device': 'android'}};
        case 'volume':
        case 'set_volume':
          final ok = await _nativeChannel.invokeMethod<bool>('setVolume', {
            'level': (params['level'] as num?)?.toInt() ?? 50,
          });
          return {'status': ok == true ? 'ok' : 'error', 'result': {'volume_set': ok == true}};
        case 'flashlight':
        case 'toggle_flashlight':
          final ok = await _nativeChannel.invokeMethod<bool>('toggleFlashlight', {
            'state': (params['state'] ?? 'toggle').toString(),
          });
          return {'status': ok == true ? 'ok' : 'error', 'result': {'flashlight': ok == true}};
        case 'toggle_dnd':
          final ok = await _nativeChannel.invokeMethod<bool>('toggleDnd', {
            'state': (params['state'] ?? 'toggle').toString(),
          });
          return {'status': ok == true ? 'ok' : 'error', 'result': {'dnd': ok == true}};
        case 'quick_settings':
          final setting = (params['setting'] ?? '').toString();
          final res = await _nativeChannel.invokeMapMethod<String, dynamic>('openQuickSettings', {
            'setting': setting,
          });
          final ok = res?['ok'] == true;
          return {
            'status': ok ? 'ok' : 'error',
            'error': res?['error'],
            'result': {'status_text': ok ? 'opened panel' : 'error', 'setting': setting},
          };
        case 'media_control':
          final ok = await _nativeChannel.invokeMethod<bool>('mediaControl', {
            'command': (params['command'] ?? 'toggle').toString(),
          });
          return {'status': ok == true ? 'ok' : 'error', 'result': {'media_control': ok == true}};
        case 'answer_call':
          final res = await _nativeChannel.invokeMapMethod<String, dynamic>('answerCall');
          final ok = res?['ok'] == true;
          return {'status': ok ? 'ok' : 'error', 'error': res?['error'], 'result': {'answered': ok}};
        case 'reject_call':
          final res = await _nativeChannel.invokeMapMethod<String, dynamic>('rejectCall');
          final ok = res?['ok'] == true;
          return {'status': ok ? 'ok' : 'error', 'error': res?['error'], 'result': {'rejected': ok}};
        case 'make_call':
          final res = await _nativeChannel.invokeMapMethod<String, dynamic>('makeCall', {
            'recipient': (params['recipient'] ?? '').toString(),
            'number': params['number']?.toString(),
            'dial_only': params['dial_only'] == true,
          });
          final ok = res?['ok'] == true;
          final dialerOnly = res?['dialer_only'] == true;
          final resStatus = (res?['result_status'] ?? (ok ? (dialerOnly ? 'opened_ui' : 'done') : 'failed')).toString();
          return {
            'status': ok ? 'ok' : 'error',
            'error': res?['error'],
            'result': {
              'called': ok && !dialerOnly,
              'dialer_only': dialerOnly,
              'status': resStatus,
            }
          };
        case 'send_sms':
          final res = await _nativeChannel.invokeMapMethod<String, dynamic>('sendSms', {
            'recipient': (params['recipient'] ?? '').toString(),
            'number': params['number']?.toString(),
            'text': (params['text'] ?? '').toString(),
          });
          final ok = res?['ok'] == true;
          return {'status': ok ? 'ok' : 'error', 'error': res?['error'], 'result': {'sms_dispatched': ok}};
        case 'send_whatsapp':
        case 'send_message':
          final ok = await _nativeChannel.invokeMethod<bool>('sendWhatsApp', {
            'recipient': (params['recipient'] ?? '').toString(),
            'message': (params['message'] ?? '').toString(),
          });
          return {'status': ok == true ? 'ok' : 'error', 'result': {'opened_whatsapp': ok == true}};
        case 'navigate_to':
          final ok = await _nativeChannel.invokeMethod<bool>('navigateTo', {
            'destination': (params['destination'] ?? '').toString(),
            'mode': (params['mode'] ?? 'driving').toString(),
          });
          return {'status': ok == true ? 'ok' : 'error', 'result': {'navigating': ok == true}};
        case 'web_search':
          final query = (params['query'] ?? '').toString();
          final engine = (params['engine'] ?? 'google').toString().toLowerCase();
          final encoded = Uri.encodeComponent(query);
          final url = engine == 'youtube'
              ? 'https://www.youtube.com/results?search_query=$encoded'
              : (engine == 'duckduckgo'
                  ? 'https://duckduckgo.com/?q=$encoded'
                  : (engine == 'bing'
                      ? 'https://www.bing.com/search?q=$encoded'
                      : 'https://www.google.com/search?q=$encoded'));
          final ok = await openUrl(url);
          return {'status': ok ? 'ok' : 'error', 'result': {'url': url}};
        case 'add_calendar_event':
          final ok = await _nativeChannel.invokeMethod<bool>('addCalendarEvent', {
            'title': (params['title'] ?? 'Event').toString(),
            'location': params['location']?.toString(),
          });
          return {'status': ok == true ? 'ok' : 'error', 'result': {'calendar_opened': ok == true}};
        case 'set_timer':
          final seconds = _parseDurationSeconds((params['duration'] ?? '60s').toString());
          final ok = await _nativeChannel.invokeMethod<bool>('setTimer', {
            'seconds': seconds,
            'label': params['label']?.toString(),
          });
          return {'status': ok == true ? 'ok' : 'error', 'result': {'timer_seconds': seconds}};
        case 'set_alarm':
          final hm = _parseHourMinute((params['time'] ?? '7:00').toString());
          final ok = await _nativeChannel.invokeMethod<bool>('setAlarm', {
            'hour': hm[0],
            'minute': hm[1],
            'label': params['label']?.toString(),
          });
          return {'status': ok == true ? 'ok' : 'error', 'result': {'alarm': hm}};
        case 'find_file':
          final matches = await fileIndex.findFile((params['query'] ?? '').toString());
          return {'status': 'ok', 'result': {'matches': matches.map((m) => m.toJson()).toList()}};
        case 'copy_to_device':
          final text = (params['text'] ?? '').toString();
          if (text.isNotEmpty) {
            await Clipboard.setData(ClipboardData(text: text));
          }
          return {'status': 'ok', 'result': {'copied': true}};
        case 'paste_from_device':
          final clip = await Clipboard.getData(Clipboard.kTextPlain);
          return {'status': 'ok', 'result': {'text': clip?.text ?? ''}};
        case 'reply_to_notification':
          final id = (params['notification_id'] ?? '').toString();
          final replyText = (params['reply_text'] ?? '').toString();
          final ok = await replyToNotification(id, replyText);
          return {'status': ok ? 'ok' : 'error', 'error': ok ? null : 'NOTIFICATION_EXPIRED'};
        case 'dismiss_notification':
          final id = (params['notification_id'] ?? '').toString();
          final ok = await dismissNotification(id);
          return {'status': ok ? 'ok' : 'error'};
        case 'clear_notifications':
          final ok = await clearNotifications();
          return {'status': ok ? 'ok' : 'error'};
        default:
          return {'status': 'error', 'error': 'unsupported'};
      }
    } catch (e) {
      return {'status': 'error', 'error': e.toString()};
    }
  }

  int _parseDurationSeconds(String raw) {
    final lower = raw.toLowerCase();
    final numMatch = RegExp(r'\d+').firstMatch(lower);
    final val = int.tryParse(numMatch?.group(0) ?? '60') ?? 60;
    if (lower.contains('hour') || lower.contains('hr')) return val * 3600;
    if (lower.contains('min')) return val * 60;
    return val;
  }

  List<int> _parseHourMinute(String raw) {
    final lower = raw.toLowerCase().trim();
    final m = RegExp(r'(\d{1,2})(?::(\d{2}))?\s*(am|pm)?').firstMatch(lower);
    if (m == null) return [7, 0];
    int h = int.tryParse(m.group(1) ?? '7') ?? 7;
    final min = int.tryParse(m.group(2) ?? '0') ?? 0;
    final ampm = m.group(3);
    if (ampm == 'pm' && h < 12) h += 12;
    if (ampm == 'am' && h == 12) h = 0;
    return [h.clamp(0, 23), min.clamp(0, 59)];
  }
}
