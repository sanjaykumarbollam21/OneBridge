import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:onebridge_mobile/files/file_index.dart';

/// Bridges Flutter to Android native telephony, notification listener,
/// foreground service, quick settings panels, and system action channels.
class BeruNativeBridgeService {
  static const MethodChannel _permChannel = MethodChannel('com.onebridge.assistant/permissions');
  static const MethodChannel _nativeChannel = MethodChannel('com.onebridge.assistant/native');
  static const EventChannel _eventChannel = EventChannel('com.onebridge.assistant/events');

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

  Future<bool> requestMicrophonePermission() async {
    if (!_useAndroid) return true;
    try {
      final res = await _permChannel.invokeMethod<bool>('requestMicrophonePermission');
      return res ?? false;
    } catch (e) {
      debugPrint('[NativeBridge] requestMicrophonePermission error: $e');
      return false;
    }
  }

  /// Requests Android CAMERA permission only when needed (e.g. pairing QR scanner).
  Future<bool> requestCameraPermission() async {
    if (!_useAndroid) return true;
    try {
      final res = await _permChannel.invokeMethod<bool>('requestCameraPermission');
      return res ?? false;
    } catch (e) {
      debugPrint('[NativeBridge] requestCameraPermission error: $e');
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

  Future<void> openAppSettings() async {
    if (!_useAndroid) return;
    try {
      await _permChannel.invokeMethod('openAppSettings');
    } catch (_) {}
  }

  Future<void> openBatteryOptimizationSettings() async {
    if (!_useAndroid) return;
    await _permChannel.invokeMethod('openBatteryOptimizationSettings');
  }

  Future<void> startForegroundService({String? peerName, bool connected = true}) async {
    if (!_useAndroid) return;
    try {
      await _nativeChannel.invokeMethod('startForegroundService', {
        'connected': connected,
        if (peerName != null) 'peer_name': peerName,
      });
    } catch (e) {
      debugPrint('[NativeBridge] startForegroundService failed: $e');
    }
  }

  Future<void> stopForegroundService() async {
    if (!_useAndroid) return;
    try {
      await _nativeChannel.invokeMethod('stopForegroundService');
    } catch (_) {}
  }

  /// Displays a local Android notification for completed file transfers.
  Future<void> showFileNotification({
    required String title,
    required String body,
  }) async {
    if (!_useAndroid) return;
    try {
      await _nativeChannel.invokeMethod('showFileNotification', {
        'title': title,
        'body': body,
      });
    } catch (_) {}
  }

  /// Opens a locally saved transfer via MediaStore Downloads or the Downloads app.
  Future<bool> openDownloadedFile({
    required String fileName,
    String? filePath,
  }) async {
    if (!_useAndroid) return false;
    try {
      return (await _nativeChannel.invokeMethod<bool>('openDownloadedFile', {
            'file_name': fileName,
            if (filePath != null && filePath.isNotEmpty) 'file_path': filePath,
          })) ??
          false;
    } catch (_) {
      return false;
    }
  }

  /// Opens the saved Downloads/OneBridge location on Android.
  Future<bool> openDownloadLocation({String? filePath}) async {
    if (!_useAndroid) return false;
    try {
      return (await _nativeChannel.invokeMethod<bool>('openDownloadLocation', {
            if (filePath != null && filePath.isNotEmpty) 'file_path': filePath,
          })) ??
          false;
    } catch (_) {
      return false;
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

  Future<String?> pickFilePath() async {
    if (!_useAndroid) return null;
    try {
      return await _nativeChannel.invokeMethod<String>('pickFile');
    } catch (_) {
      return null;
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

  /// Launches Android OS MediaProjection consent and starts the view-only WebRTC stream.
  Future<bool> startScreenMirror({
    required String sessionId,
    required String peerName,
  }) async {
    if (!_useAndroid) return true;
    try {
      return (await _nativeChannel.invokeMethod<bool>('startScreenMirror', {
            'session_id': sessionId,
            'peer_name': peerName,
          })) ??
          false;
    } catch (e) {
      debugPrint('[NativeBridge] startScreenMirror error: $e');
      return false;
    }
  }

  Future<bool> handleScreenMirrorAnswer({
    required String sessionId,
    required String sdp,
  }) async {
    if (!_useAndroid) return true;
    try {
      return (await _nativeChannel.invokeMethod<bool>('handleScreenMirrorAnswer', {
            'session_id': sessionId,
            'sdp': sdp,
          })) ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> addScreenMirrorIceCandidate({
    required String sessionId,
    required String candidate,
    String? sdpMid,
    int? sdpMLineIndex,
  }) async {
    if (!_useAndroid) return true;
    try {
      return (await _nativeChannel.invokeMethod<bool>('addScreenMirrorIceCandidate', {
            'session_id': sessionId,
            'candidate': candidate,
            'sdpMid': sdpMid,
            'sdpMLineIndex': sdpMLineIndex ?? 0,
          })) ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<void> stopScreenMirror({String reason = 'user_stopped'}) async {
    if (!_useAndroid) return;
    try {
      await _nativeChannel.invokeMethod('stopScreenMirror', {'reason': reason});
    } catch (_) {}
  }

  Future<bool> isScreenMirrorActive() async {
    if (!_useAndroid) return false;
    try {
      return (await _nativeChannel.invokeMethod<bool>('isScreenMirrorActive')) ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<Map<String, dynamic>> getDeviceTelemetry() async {
    if (!_useAndroid) {
      return {
        'battery_pct': 85,
        'charging': false,
        'wifi_connected': true,
      };
    }
    try {
      final res = await _nativeChannel.invokeMapMethod<String, dynamic>('getDeviceTelemetry');
      return Map<String, dynamic>.from(res ?? {});
    } catch (e) {
      debugPrint('[NativeBridge] getDeviceTelemetry error: $e');
      return {};
    }
  }

  Future<Map<String, dynamic>> executeSkillAction(String action, Map<String, dynamic> params) async {
    if (!_useAndroid) {
      if (action == 'make_call') {
        final dialOnly = params['dial_only'] == true;
        final outcome = dialOnly ? 'opened_ui' : 'done';
        return {
          'status': 'ok',
          'outcome': outcome,
          'result': {
            'called': !dialOnly,
            'dialer_only': dialOnly,
            'status': outcome,
          }
        };
      }
      if (action == 'send_whatsapp' || action == 'send_message') {
        if (params['whatsapp_installed'] == false) {
          return {
            'status': 'error',
            'outcome': 'unsupported',
            'error': 'WhatsApp is not installed',
            'result': {
              'opened_whatsapp': false,
              'whatsapp_installed': false,
              'status': 'unsupported',
              'missing': 'WhatsApp',
            },
          };
        }
        return {
          'status': 'ok',
          'outcome': 'opened_ui',
          'result': {'opened_whatsapp': true, 'status': 'opened_ui'},
        };
      }
      if (action == 'quick_settings') {
        final setting = (params['setting'] ?? '').toString().toLowerCase();
        const panelTargets = {'wifi', 'bluetooth', 'data', 'mobile_data', 'hotspot', 'airplane_mode', 'battery_saver', 'auto_rotate'};
        if (setting == 'brightness') {
          if (params['write_settings'] == true) {
            return {
              'status': 'ok',
              'outcome': 'done',
              'result': {'status': 'done', 'setting': 'brightness', 'value': params['value'] ?? 60},
            };
          }
          return {
            'status': 'error',
            'outcome': 'permission_missing',
            'error': 'WRITE_SETTINGS permission missing',
            'result': {'status': 'permission_missing', 'missing': 'WRITE_SETTINGS', 'setting': 'brightness'},
          };
        }
        if (panelTargets.contains(setting)) {
          return {
            'status': 'ok',
            'outcome': 'opened_ui',
            'result': {'status': 'opened_ui', 'status_text': 'opened panel', 'setting': setting},
          };
        }
        return {
          'status': 'error',
          'outcome': 'unsupported',
          'error': 'Unsupported quick_settings target: $setting',
          'result': {'status': 'unsupported', 'missing': setting, 'setting': setting},
        };
      }
      if (action == 'open_app') {
        final appName = (params['app_name'] ?? '').toString().trim();
        if (appName.isEmpty) {
          return {
            'status': 'error',
            'outcome': 'unsupported',
            'error': 'Missing app_name',
            'result': {'status': 'unsupported', 'missing': 'app_name'},
          };
        }
        return {
          'status': 'ok',
          'outcome': 'done',
          'result': {'status': 'done', 'opened_app': true, 'app_name': appName},
        };
      }
      if (action == 'get_battery') {
        final telemetry = await getDeviceTelemetry();
        return {
          'status': 'ok',
          'outcome': 'done',
          'result': {
            'status': 'done',
            ...telemetry,
          },
        };
      }
      if (action == 'open_website') {
        final raw = (params['url'] ?? '').toString().trim();
        final uri = Uri.tryParse(raw.contains('://') ? raw : 'https://$raw');
        if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https') || !uri.host.contains('.')) {
          return {'status': 'error', 'outcome': 'failed', 'error': 'Invalid website URL'};
        }
        return {
          'status': 'ok',
          'outcome': 'opened_ui',
          'result': {'status': 'opened_ui', 'opened_website': true, 'url': uri.toString(), 'host': uri.host},
        };
      }
      if (action == 'lock' || action == 'lock_device') {
        return {
          'status': 'error',
          'outcome': 'unsupported',
          'error': '$action is not supported on android',
          'result': {'status': 'unsupported', 'missing': action},
        };
      }
      return {'status': 'ok', 'outcome': 'done', 'result': {'simulated': true, 'action': action, 'status': 'done'}};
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
            'value': (params['value'] as num?)?.toInt(),
          });
          final ok = res?['ok'] == true;
          final outcome = (res?['result_status'] ?? (ok ? 'opened_ui' : 'failed')).toString();
          return {
            'status': ok ? 'ok' : 'error',
            'outcome': outcome,
            'error': res?['error'],
            'result': {
              'status': outcome,
              'status_text': outcome == 'opened_ui' ? 'opened panel' : outcome,
              'setting': setting,
              if (res?['missing'] != null) 'missing': res?['missing'],
            },
          };
        case 'media_control':
          final ok = await _nativeChannel.invokeMethod<bool>('mediaControl', {
            'command': (params['command'] ?? 'toggle').toString(),
          });
          return {'status': ok == true ? 'ok' : 'error', 'result': {'media_control': ok == true}};
        case 'open_app':
          final appName = (params['app_name'] ?? '').toString().trim();
          final res = await _nativeChannel.invokeMapMethod<String, dynamic>('openApp', {
            'app_name': appName,
          });
          final ok = res?['ok'] == true;
          final outcome = (res?['result_status'] ?? (ok ? 'done' : 'failed')).toString();
          return {
            'status': ok ? 'ok' : 'error',
            'outcome': outcome,
            'error': res?['error'],
            'result': {
              'status': outcome,
              'opened_app': ok,
              'app_name': appName,
              if (res?['package_name'] != null) 'package_name': res?['package_name'],
              if (res?['missing'] != null) 'missing': res?['missing'],
            },
          };
        case 'answer_call':
          final res = await _nativeChannel.invokeMapMethod<String, dynamic>('answerCall');
          final ok = res?['ok'] == true;
          final err = res?['error']?.toString();
          final permMissing = err != null && err.contains('permission missing');
          final outcome = ok ? 'done' : (permMissing ? 'permission_missing' : 'failed');
          return {
            'status': ok ? 'ok' : 'error',
            'outcome': outcome,
            'error': err,
            'result': {'status': outcome, 'answered': ok, if (permMissing) 'missing': 'ANSWER_PHONE_CALLS'},
          };
        case 'reject_call':
          final res = await _nativeChannel.invokeMapMethod<String, dynamic>('rejectCall');
          final ok = res?['ok'] == true;
          final err = res?['error']?.toString();
          final permMissing = err != null && err.contains('permission missing');
          final outcome = ok ? 'done' : (permMissing ? 'permission_missing' : 'failed');
          return {
            'status': ok ? 'ok' : 'error',
            'outcome': outcome,
            'error': err,
            'result': {'status': outcome, 'rejected': ok, if (permMissing) 'missing': 'ANSWER_PHONE_CALLS'},
          };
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
            'outcome': resStatus,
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
          final err = res?['error']?.toString();
          final permMissing = err != null && err.contains('permission missing');
          final outcome = ok ? 'done' : (permMissing ? 'permission_missing' : 'failed');
          return {
            'status': ok ? 'ok' : 'error',
            'outcome': outcome,
            'error': err,
            'result': {'status': outcome, 'sms_dispatched': ok, if (permMissing) 'missing': 'SEND_SMS'},
          };
        case 'send_whatsapp':
        case 'send_message':
          final res = await _nativeChannel.invokeMapMethod<String, dynamic>('sendWhatsApp', {
            'recipient': (params['recipient'] ?? '').toString(),
            'message': (params['message'] ?? '').toString(),
          });
          final ok = res?['ok'] == true;
          final outcome = (res?['result_status'] ?? (ok ? 'opened_ui' : 'failed')).toString();
          return {
            'status': ok ? 'ok' : 'error',
            'outcome': outcome,
            'error': res?['error'],
            'result': {
              'status': outcome,
              'opened_whatsapp': res?['opened_whatsapp'] == true,
              if (res?['whatsapp_installed'] != null) 'whatsapp_installed': res?['whatsapp_installed'],
              if (res?['missing'] != null) 'missing': res?['missing'],
            },
          };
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
        case 'open_website':
          final rawSite = (params['url'] ?? '').toString().trim();
          final siteUri = Uri.tryParse(rawSite.contains('://') ? rawSite : 'https://$rawSite');
          if (siteUri == null || (siteUri.scheme != 'http' && siteUri.scheme != 'https') || !siteUri.host.contains('.')) {
            return {'status': 'error', 'outcome': 'failed', 'error': 'Invalid website URL'};
          }
          final siteOk = await openUrl(siteUri.toString());
          return {
            'status': siteOk ? 'ok' : 'error',
            'outcome': siteOk ? 'opened_ui' : 'failed',
            'result': {'status': siteOk ? 'opened_ui' : 'failed', 'opened_website': siteOk, 'url': siteUri.toString(), 'host': siteUri.host},
          };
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
        case 'get_battery':
          final telemetry = await getDeviceTelemetry();
          if (telemetry['battery_pct'] == null) {
            return {
              'status': 'error',
              'outcome': 'failed',
              'error': 'Battery status unavailable',
              'result': {'status': 'failed'},
            };
          }
          return {
            'status': 'ok',
            'outcome': 'done',
            'result': {'status': 'done', ...telemetry},
          };
        default:
          return {
            'status': 'error',
            'outcome': 'unsupported',
            'error': '$action is not supported on android',
            'result': {'status': 'unsupported', 'missing': action},
          };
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
