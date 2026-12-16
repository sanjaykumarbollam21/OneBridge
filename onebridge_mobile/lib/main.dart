import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'package:onebridge_mobile/clipboard/clipboard_action.dart';
import 'package:onebridge_mobile/files/send_files_screen.dart';
import 'package:onebridge_mobile/files/transfer_client.dart';
import 'package:onebridge_mobile/handover/handover_client.dart';
import 'package:onebridge_mobile/l10n/onebridge_localizations.dart';
import 'package:onebridge_mobile/screens/onboarding_screen.dart';
import 'package:onebridge_mobile/screens/pairing_scanner_screen.dart';
import 'package:onebridge_mobile/screens/voice_mode_screen.dart';
import 'package:onebridge_mobile/services/native_bridge.dart';
import 'package:onebridge_mobile/settings/app_permissions_screen.dart';
import 'package:onebridge_mobile/settings/personalization_screen.dart';
import 'package:onebridge_mobile/theme/onebridge_theme.dart';
import 'package:onebridge_mobile/voice/audio_capture.dart';
import 'package:onebridge_mobile/voice/tts_player.dart';
import 'package:onebridge_mobile/voice/voice_client.dart';
import 'package:onebridge_mobile/voice/wake_word_service.dart';
import 'package:onebridge_mobile/widgets/onebridge_floating_nav_bar.dart';
import 'package:onebridge_mobile/widgets/onebridge_loaders.dart';
import 'package:onebridge_mobile/widgets/onebridge_orb.dart';
import 'package:onebridge_mobile/widgets/confirmation_card.dart';
import 'package:onebridge_mobile/widgets/onebridge_brand.dart';

class QrPairingPayload {
  final String code;
  final String sessionId;
  final String hubUrl;
  final String hostDeviceId;

  const QrPairingPayload({
    this.code = '',
    this.sessionId = '',
    this.hubUrl = '',
    this.hostDeviceId = '',
  });
}

QrPairingPayload parseQrPairingPayload(String raw, String fallbackHubUrl) {
  final trimmed = raw.trim();
  final cleanFallback = fallbackHubUrl.trim().replaceAll(RegExp(r'/+$'), '');
  if (trimmed.isEmpty) {
    return QrPairingPayload(hubUrl: cleanFallback);
  }
  try {
    final decoded = jsonDecode(trimmed);
    if (decoded is Map) {
      final hub = (decoded['hub_url'] ?? cleanFallback)
          .toString()
          .trim()
          .replaceAll(RegExp(r'/+$'), '');
      final sid = (decoded['session_id'] ?? '').toString().trim().toUpperCase();
      final code = (decoded['code'] ?? '').toString().trim().toUpperCase();
      final hostId = (decoded['host_device_id'] ?? '').toString().trim();
      return QrPairingPayload(
        code: code,
        sessionId: sid,
        hubUrl: hub,
        hostDeviceId: hostId,
      );
    }
  } catch (_) {}

  final uri = Uri.tryParse(trimmed);
  if (uri != null &&
      (uri.scheme == 'onebridge' || uri.scheme == 'beru') &&
      uri.queryParameters.isNotEmpty) {
    final hub = (uri.queryParameters['hub'] ?? cleanFallback)
        .trim()
        .replaceAll(RegExp(r'/+$'), '');
    final sid = (uri.queryParameters['session_id'] ?? '').trim().toUpperCase();
    final code = (uri.queryParameters['code'] ?? '').trim().toUpperCase();
    return QrPairingPayload(code: code, sessionId: sid, hubUrl: hub);
  }

  return QrPairingPayload(
    code: trimmed.toUpperCase(),
    hubUrl: cleanFallback,
  );
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const BeruApp());
}

class BeruApp extends StatefulWidget {
  const BeruApp({super.key});

  @override
  State<BeruApp> createState() => _BeruAppState();
}

class _BeruAppState extends State<BeruApp> {
  ThemeMode _themeMode = ThemeMode.light;
  String _localeCode = 'en';

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'OneBridge',
      debugShowCheckedModeBanner: false,
      theme: BeruTheme.light(),
      darkTheme: BeruTheme.dark(),
      themeMode: _themeMode,
      home: BeruHomePage(
        localeCode: _localeCode,
        isDarkMode: _themeMode == ThemeMode.dark,
        onToggleTheme: (dark) => setState(
            () => _themeMode = dark ? ThemeMode.dark : ThemeMode.light),
        onChangeLocale: (code) => setState(() => _localeCode = code),
      ),
    );
  }
}

class BeruHomePage extends StatefulWidget {
  final String localeCode;
  final bool isDarkMode;
  final ValueChanged<bool>? onToggleTheme;
  final ValueChanged<String>? onChangeLocale;
  final ValueNotifier<String>? connectionStatusNotifierForTest;
  final List<Map<String, String>>? initialRecentTransfersForTest;
  final ValueChanged<Map<String, String>>? onOpenTransferForTest;
  final List<Map<String, dynamic>>? initialOnlineDevicesForTest;

  const BeruHomePage({
    super.key,
    this.localeCode = 'en',
    this.isDarkMode = true,
    this.onToggleTheme,
    this.onChangeLocale,
    this.connectionStatusNotifierForTest,
    this.initialRecentTransfersForTest,
    this.onOpenTransferForTest,
    this.initialOnlineDevicesForTest,
  });

  @override
  State<BeruHomePage> createState() => _BeruHomePageState();
}

class _BeruHomePageState extends State<BeruHomePage> {
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  static const List<String> _androidCapabilities = [
    'ping',
    'notify',
    'lock',
    'volume',
    'set_volume',
    'open_app',
    'flashlight',
    'toggle_flashlight',
    'set_alarm',
    'set_reminder',
    'send_message',
    'send_whatsapp',
    'send_sms',
    'answer_call',
    'reject_call',
    'make_call',
    'reply_to_notification',
    'dismiss_notification',
    'clear_notifications',
    'read_notifications',
    'set_timer',
    'toggle_dnd',
    'quick_settings',
    'media_control',
    'add_calendar_event',
    'navigate_to',
    'web_search',
    'open_website',
    'copy_to_device',
    'paste_from_device',
    'continue_on_device',
    'find_file',
    'send_file',
    'get_battery',
  ];

  // Credentials & state
  bool _initializing = true;
  String _hubUrl = '';
  String _deviceToken = '';
  String _deviceId = '';
  String _profileName = '';
  String _connectionStatus = 'offline'; // connected, reconnecting, offline
  bool _deviceRevoked = false;
  int _tabIndex = 0;

  // Devices & pairing
  List<Map<String, dynamic>> _onlineDevices = [];
  String _commandStatus = '';
  String? _pendingCommandId;
  Timer? _commandTimeoutTimer;

  // Voice & Dialog
  BeruOrbState _orbState = BeruOrbState.idle;
  String _speechLanguage = 'auto';
  String _liveTranscript = '';
  String _assistantReply = '';
  PendingConfirmationItem? _pendingConfirm;
  final ValueNotifier<VoiceModeViewState> _voiceModeNotifier =
      ValueNotifier<VoiceModeViewState>(const VoiceModeViewState());
  bool _voiceModeOpen = false;
  bool _voiceTogglePending = false;
  bool _disposing = false;
  final List<Map<String, String>> _recentActivity = [];
  final AudioCapture _audioCapture = AudioCapture();
  final TTSPlayer _ttsPlayer = TTSPlayer();
  final WakeWordService _wakeWordService = WakeWordService();
  BeruVoiceClient? _voiceClient;

  // Alerts (Calls & Notifications)
  Map<String, dynamic>? _activeCall;
  final List<Map<String, dynamic>> _notifications = [];
  final Map<String, TextEditingController> _replyControllers = {};
  List<String> _allowlistPackages = [];
  Map<String, dynamic>? _smsQuota;

  // Native & WS
  final BeruNativeBridgeService _nativeBridge = BeruNativeBridgeService();
  late final MobileClipboardAction _clipboardAction;
  late final MobileHandoverClient _handoverClient;
  WebSocketChannel? _channel;
  bool _shouldReconnect = false;
  int _reconnectAttempts = 0;
  Timer? _reconnectTimer;
  Timer? _telemetryTimer;

  final TextEditingController _commandController = TextEditingController();
  final TextEditingController _hubUrlController = TextEditingController();
  final List<Map<String, String>> _recentTransfers = [];
  final Set<String> _handledTransferIds = {};
  String _notifFilter = 'all';
  bool _shareNotifications = true;
  bool _fileAccessEnabled = true;
  bool _isRefreshing = false;
  Map<String, bool> _permStatus = {};

  // View-only screen mirroring (per-session explicit consent)
  bool _screenMirrorActive = false;
  bool _mirrorConsentOpen = false;
  String? _mirrorSessionId;
  String _mirrorPeerName = 'Windows PC';

  BeruStrings get _strings => BeruStrings(widget.localeCode);

  @override
  void initState() {
    super.initState();
    _clipboardAction = MobileClipboardAction(
      sendWsMessage: (jsonMap) => _channel?.sink.add(jsonEncode(jsonMap)),
      deviceId: _deviceId,
    );
    _handoverClient = MobileHandoverClient(
      sendWsMessage: (jsonMap) => _channel?.sink.add(jsonEncode(jsonMap)),
      deviceId: _deviceId,
    );
    if (widget.initialRecentTransfersForTest != null) {
      _recentTransfers.addAll(widget.initialRecentTransfersForTest!);
    }
    if (widget.initialOnlineDevicesForTest != null) {
      _onlineDevices = List<Map<String, dynamic>>.from(
        widget.initialOnlineDevicesForTest!,
      );
    }
    if (widget.connectionStatusNotifierForTest != null) {
      _connectionStatus = widget.connectionStatusNotifierForTest!.value;
      widget.connectionStatusNotifierForTest!
          .addListener(_onTestConnectionStatusChanged);
    }
    _loadStoredCredentials();
    _refreshPermissions();
    _nativeBridge.listenEvents(_handleNativeEvent);
  }

  void _onTestConnectionStatusChanged() {
    if (!mounted || widget.connectionStatusNotifierForTest == null) return;
    setState(() {
      _connectionStatus = widget.connectionStatusNotifierForTest!.value;
    });
  }

  Future<void> _refreshPermissions() async {
    final map = await _nativeBridge.checkPermissionStatus();
    if (mounted) {
      setState(() => _permStatus = map);
    }
  }

  @override
  void dispose() {
    _disposing = true;
    widget.connectionStatusNotifierForTest
        ?.removeListener(_onTestConnectionStatusChanged);
    _shouldReconnect = false;
    _reconnectTimer?.cancel();
    _telemetryTimer?.cancel();
    _commandTimeoutTimer?.cancel();
    _channel?.sink.close();
    if (_voiceClient != null) {
      _voiceClient!.onStateChange = null;
      _voiceClient!.onTranscript = null;
      _voiceClient!.onReply = null;
      _voiceClient!.cancelSession();
    }
    _voiceModeNotifier.dispose();
    _audioCapture.dispose();
    _nativeBridge.dispose();
    _commandController.dispose();
    _hubUrlController.dispose();
    for (final c in _replyControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _loadStoredCredentials() async {
    try {
      final savedUrl = await _storage.read(key: 'hub_url');
      final savedToken = await _storage.read(key: 'device_token');
      final savedId = await _storage.read(key: 'device_id');
      final savedLang = await _storage.read(key: 'speech_language');
      final savedProfileName = await _storage.read(key: 'profile_name');

      if (!mounted) return;
      setState(() {
        _hubUrl = savedUrl?.trim() ?? '';
        _hubUrlController.text = _hubUrl;
        _deviceToken = savedToken?.trim() ?? '';
        _deviceId = savedId?.trim() ?? '';
        _profileName = savedProfileName?.trim() ?? '';
        _speechLanguage = _normalizeSpeechLanguage(savedLang);
        _clipboardAction.deviceId = _deviceId;
        _handoverClient.deviceId = _deviceId;
        _initializing = false;
        _orbState =
            _deviceToken.isEmpty ? BeruOrbState.disabled : BeruOrbState.idle;
      });
      _syncVoiceMode();

      if (_deviceToken.isNotEmpty &&
          _hubUrl.isNotEmpty &&
          widget.connectionStatusNotifierForTest == null) {
        _shouldReconnect = true;
        _connectWebSocket();
        _fetchAlertsAndQuota();
      }
    } catch (_) {
      if (mounted) setState(() => _initializing = false);
    }
  }

  Future<void> _saveHubUrl(String url) async {
    final clean = url.trim().replaceAll(RegExp(r'/+$'), '');
    await _storage.write(key: 'hub_url', value: clean);
    setState(() {
      _hubUrl = clean;
      _hubUrlController.text = clean;
    });
    if (_deviceToken.isNotEmpty) {
      _disconnectWebSocket();
      _shouldReconnect = true;
      _connectWebSocket();
    }
  }

  String _resolveUsername() {
    // Use only the explicit user-configured profile name; never fall back to raw hardware model strings.
    return _profileName.trim();
  }

  String _homeGreeting() {
    final username = _resolveUsername();
    return username.isNotEmpty ? 'Hello, $username' : 'Hello';
  }

  String _profileInitials() {
    final trimmed = _profileName.trim();
    if (trimmed.isEmpty) return 'OB';
    final parts =
        trimmed.split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.length >= 2) {
      return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
    }
    return trimmed[0].toUpperCase();
  }

  Future<void> _saveProfileName(String rawName) async {
    final clean = rawName.trim();
    if (clean.isEmpty) {
      await _storage.delete(key: 'profile_name');
    } else {
      await _storage.write(key: 'profile_name', value: clean);
    }
    if (mounted) {
      setState(() => _profileName = clean);
    }
  }

  Future<void> _showEditProfileNameDialog(BeruPalette palette) async {
    final saved = await showDialog<String>(
      context: context,
      builder: (_) => _EditProfileNameDialog(
        initialName: _profileName,
        palette: palette,
      ),
    );
    if (saved != null) {
      await _saveProfileName(saved);
    }
  }

  bool _hasLocalCopy(Map<String, String> transfer) {
    final localPath = (transfer['path'] ?? '').trim();
    if (localPath.isEmpty) return false;
    if (localPath.startsWith('Download/')) return true;
    try {
      return File(localPath).existsSync();
    } catch (_) {
      return false;
    }
  }

  bool _isReceivedTransfer(Map<String, String> transfer) {
    final direction = (transfer['direction'] ?? '').trim().toLowerCase();
    if (direction == 'sent') return false;
    if (direction == 'received') return _hasLocalCopy(transfer);
    final status = (transfer['status'] ?? '').trim().toLowerCase();
    return status == 'received' && _hasLocalCopy(transfer);
  }

  Future<void> _openTransferLocation(Map<String, String> transfer) async {
    if (!_isReceivedTransfer(transfer)) return;
    if (widget.onOpenTransferForTest != null) {
      widget.onOpenTransferForTest!(transfer);
      return;
    }
    final opened = await _nativeBridge.openDownloadLocation(
      filePath: transfer['path'],
    );
    if (!opened && mounted) {
      _showSnack(
        'Saved at ${transfer['path'] ?? 'Downloads/OneBridge'}',
      );
    }
  }

  Future<void> _openRecentTransfer(Map<String, String> transfer) async {
    if (!_hasLocalCopy(transfer)) return;
    if (widget.onOpenTransferForTest != null) {
      widget.onOpenTransferForTest!(transfer);
      return;
    }
    final opened = await _nativeBridge.openDownloadedFile(
      fileName: (transfer['name'] ?? '').toString(),
      filePath: transfer['path'],
    );
    if (!opened && mounted) {
      _showSnack(
        'Could not open ${transfer['name'] ?? 'file'}. Stored at ${transfer['path'] ?? 'Downloads/OneBridge'}',
      );
    }
  }

  Future<String> _getDeviceName() async {
    try {
      if (Platform.isAndroid) {
        final info = await DeviceInfoPlugin().androidInfo;
        final mfg = info.manufacturer;
        final model = info.model;
        return model.toLowerCase().startsWith(mfg.toLowerCase())
            ? model
            : '$mfg $model';
      }
    } catch (_) {}
    return 'Android Phone';
  }

  String _extractHubError(String rawBody, int statusCode) {
    try {
      final parsed = jsonDecode(rawBody);
      if (parsed is Map && parsed['detail'] != null) {
        return parsed['detail'].toString();
      }
    } catch (_) {}
    final trimmed = rawBody.trim();
    return trimmed.isNotEmpty ? trimmed : 'HTTP $statusCode';
  }

  Future<bool> _registerFirstDevice(String hubUrl) async {
    try {
      final devName = await _getDeviceName();
      final res = await http
          .post(
            Uri.parse('$hubUrl/register-first-device'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'device_name': devName,
              'platform': 'android',
              'capabilities': _androidCapabilities,
            }),
          )
          .timeout(const Duration(seconds: 5));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        await _persistAuth(
            hubUrl, data['token'].toString(), data['device_id'].toString());
        return true;
      }
      _showSnack(
          'Registration failed: ${_extractHubError(res.body, res.statusCode)}');
    } catch (e) {
      _showSnack('Error connecting to hub: $e');
    }
    return false;
  }

  Future<PairingAttemptResult> _pairWithCodeOutcome(
      String hubUrl, String code) async {
    try {
      final devName = await _getDeviceName();
      final res = await http
          .post(
            Uri.parse('$hubUrl/pair/complete'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'code': code.trim().toUpperCase(),
              'device_name': devName,
              'platform': 'android',
              'capabilities': _androidCapabilities,
              if (_deviceId.isNotEmpty) 'current_device_id': _deviceId,
            }),
          )
          .timeout(const Duration(seconds: 5));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        await _persistAuth(
            hubUrl, data['token'].toString(), data['device_id'].toString());
        return const PairingAttemptResult.success(
            'Connected to OneBridge Hub');
      }
      final detail = _extractHubError(res.body, res.statusCode);
      if (res.statusCode == 409) {
        return PairingAttemptResult.alreadyPaired(detail);
      }
      if (res.statusCode == 404 ||
          detail.toLowerCase().contains('expired')) {
        return const PairingAttemptResult.expiredCode();
      }
      return PairingAttemptResult.invalidQr(detail);
    } catch (_) {
      return const PairingAttemptResult.networkError(
          'Could not reach OneBridge Hub on your Wi-Fi network.');
    }
  }

  Future<bool> _pairWithCode(String hubUrl, String code) async {
    final result = await _pairWithCodeOutcome(hubUrl, code);
    if (result.status == PairingScanState.success) {
      return true;
    }
    _showSnack(result.detail ?? 'Pairing failed');
    return false;
  }

  Future<void> _persistAuth(
      String hubUrl, String token, String deviceId) async {
    _disconnectWebSocket();
    await _storage.write(key: 'hub_url', value: hubUrl);
    await _storage.write(key: 'device_token', value: token);
    await _storage.write(key: 'device_id', value: deviceId);
    setState(() {
      _hubUrl = hubUrl;
      _hubUrlController.text = hubUrl;
      _deviceToken = token;
      _deviceId = deviceId;
      _clipboardAction.deviceId = deviceId;
      _handoverClient.deviceId = deviceId;
      _deviceRevoked = false;
      _orbState = BeruOrbState.idle;
    });
    _shouldReconnect = true;
    _connectWebSocket();
    _fetchAlertsAndQuota();
  }

  Future<String?> _scanQr() async {
    return Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => PairingScannerScreen(
          nativeBridge: _nativeBridge,
        ),
      ),
    );
  }

  // --- WebSocket & Ticket Flow ---

  Future<void> _connectWebSocket() async {
    if (_deviceToken.isEmpty || _hubUrl.isEmpty) return;

    _reconnectTimer?.cancel();
    setState(() {
      _connectionStatus =
          _reconnectAttempts > 0 ? 'reconnecting' : 'connecting';
    });

    try {
      final ticketRes = await http.post(
        Uri.parse('$_hubUrl/auth/ticket'),
        headers: {
          'Authorization': 'Bearer $_deviceToken',
          'Content-Type': 'application/json',
        },
      ).timeout(const Duration(seconds: 5));

      if (ticketRes.statusCode == 401) {
        await _handleRevoked();
        return;
      }
      if (ticketRes.statusCode != 200) {
        throw Exception('Ticket failed (${ticketRes.statusCode})');
      }

      final ticket = jsonDecode(ticketRes.body)['ticket'].toString();
      final wsBase = _hubUrl
          .replaceFirst(RegExp(r'^https://'), 'wss://')
          .replaceFirst(RegExp(r'^http://'), 'ws://');
      final uri = Uri.parse('$wsBase/ws?ticket=$ticket&protocol_version=2.0');

      _channel = WebSocketChannel.connect(uri);
      _startTelemetryTimer();
      _channel!.stream.listen(
        (data) {
          _reconnectAttempts = 0;
          if (_connectionStatus != 'connected') {
            setState(() {
              _connectionStatus = 'connected';
              if (_orbState == BeruOrbState.disabled) {
                _orbState = BeruOrbState.idle;
              }
            });
            _pushDeviceTelemetry();
          }
          _handleWsMessage(data);
        },
        onError: (_) => _handleWsDisconnect(),
        onDone: () {
          if (_channel?.closeCode == 1008) {
            _handleRevoked();
          } else {
            _handleWsDisconnect();
          }
        },
      );
    } catch (_) {
      _handleWsDisconnect();
    }
  }

  Future<void> _handleRevoked() async {
    _shouldReconnect = false;
    _reconnectTimer?.cancel();
    await _storage.delete(key: 'device_token');
    await _storage.delete(key: 'device_id');
    if (mounted) {
      setState(() {
        _deviceToken = '';
        _deviceId = '';
        _onlineDevices = [];
        _connectionStatus = 'offline';
        _deviceRevoked = true;
        _orbState = BeruOrbState.disabled;
      });
    }
  }

  void _handleWsDisconnect() {
    if (!mounted) return;
    _telemetryTimer?.cancel();
    setState(() {
      _connectionStatus = _shouldReconnect ? 'reconnecting' : 'offline';
    });
    if (_shouldReconnect) {
      _nativeBridge.startForegroundService(connected: false);
      _reconnectAttempts++;
      final base = (_reconnectAttempts < 5) ? (1 << _reconnectAttempts) : 16;
      final jitter = Random().nextInt(1000);
      _reconnectTimer =
          Timer(Duration(seconds: base, milliseconds: jitter), () {
        if (_shouldReconnect) _connectWebSocket();
      });
    }
  }

  void _disconnectWebSocket() {
    _stopScreenMirror(reason: 'disconnected');
    _shouldReconnect = false;
    _reconnectTimer?.cancel();
    _telemetryTimer?.cancel();
    _channel?.sink.close();
    setState(() => _connectionStatus = 'offline');
  }

  void _startTelemetryTimer() {
    _telemetryTimer?.cancel();
    _telemetryTimer = Timer.periodic(const Duration(seconds: 45), (_) {
      if (_connectionStatus == 'connected') {
        _pushDeviceTelemetry();
      }
    });
  }

  Future<void> _pushDeviceTelemetry() async {
    if (_connectionStatus != 'connected' || _channel == null) return;
    try {
      final telemetry = await _nativeBridge.getDeviceTelemetry();
      if (telemetry.isNotEmpty) {
        _channel?.sink.add(jsonEncode({
          'type': 'device_telemetry',
          'telemetry': telemetry,
        }));
      }
    } catch (_) {}
  }

  void _handleWsMessage(dynamic raw) {
    try {
      final msg = jsonDecode(raw.toString()) as Map<String, dynamic>;
      final type = msg['type']?.toString();

      switch (type) {
        case 'devices':
          final list = (msg['online'] as List? ?? [])
              .map((e) => Map<String, dynamic>.from(e as Map))
              .toList();
          setState(() => _onlineDevices = list);
          final pcPeer = list.firstWhere(
            (d) => d['platform'] == 'windows',
            orElse: () => <String, dynamic>{},
          );
          _nativeBridge.startForegroundService(
            peerName: pcPeer.isNotEmpty ? pcPeer['name']?.toString() : null,
            connected: _connectionStatus == 'connected',
          );
          break;
        case 'notification_snapshot':
          final list = (msg['notifications'] as List? ?? [])
              .map((e) => Map<String, dynamic>.from(e as Map))
              .toList();
          setState(() {
            _notifications
              ..clear()
              ..addAll(list);
          });
          break;
        case 'notification_mirror':
          final item = Map<String, dynamic>.from(msg['notification'] as Map);
          setState(() {
            _notifications.removeWhere((n) => n['id'] == item['id']);
            _notifications.insert(0, item);
          });
          break;
        case 'notification_dismissed':
          final nid = msg['notification_id']?.toString();
          setState(() => _notifications.removeWhere((n) => n['id'] == nid));
          break;
        case 'notification_action':
          _handleRemoteNotificationAction(msg);
          break;
        case 'notification_clear_all':
          _nativeBridge.clearNotifications();
          setState(() => _notifications.clear());
          break;
        case 'call_state':
          final state = msg['state']?.toString() ?? 'ended';
          setState(() {
            _activeCall = state == 'ended' ? null : msg;
          });
          break;
        case 'call_action':
          _handleRemoteCallAction(msg);
          break;
        case 'confirm_request':
          setState(() {
            _orbState = BeruOrbState.confirming;
            _pendingConfirm = PendingConfirmationItem(
              confirmationId: msg['confirmation_id'].toString(),
              skill: msg['skill'].toString(),
              level: (msg['confirmation_level'] ?? 'hard').toString(),
              target: (msg['target'] ?? 'self').toString(),
              params: Map<String, dynamic>.from(msg['params'] as Map? ?? {}),
              prompt: (msg['prompt'] ?? 'Confirm action?').toString(),
            );
          });
          _syncVoiceMode();
          break;
        case 'clarify':
          setState(() {
            _orbState = BeruOrbState.idle;
            _assistantReply = (msg['question'] ?? '').toString();
          });
          _syncVoiceMode();
          break;
        case 'wake_grant':
          _openVoiceMode(startListening: true);
          break;
        case 'command_status':
          final cmdId = msg['command_id']?.toString();
          final status = msg['status']?.toString() ?? 'unknown';
          if (cmdId != null && cmdId == _pendingCommandId) {
            _commandTimeoutTimer?.cancel();
            setState(() => _commandStatus = status);
          } else {
            final err = msg['error']?.toString();
            final dataMap = msg['data'] as Map<String, dynamic>?;
            final steps = (dataMap?['completed_steps'] as List?) ?? const [];
            final lastStepData = steps.isNotEmpty
                ? ((steps.last as Map)['result']?['data'] as Map?)
                : null;
            String replyText;
            if (status != 'ok') {
              replyText = err ?? 'Command $status';
            } else if (lastStepData?['opened_whatsapp'] == true) {
              replyText = 'Message is ready, tap send.';
            } else if (lastStepData?['status_text'] == 'opened panel') {
              replyText =
                  'Opened ${lastStepData?['setting'] ?? 'settings'} panel.';
            } else if (lastStepData?['summary'] != null) {
              replyText = lastStepData!['summary'].toString();
            } else if (lastStepData?['battery_pct'] != null) {
              final pct = lastStepData!['battery_pct'];
              final charging = lastStepData['charging'] == true ? ' (charging)' : '';
              replyText = 'Phone battery is $pct%$charging.';
            } else if (lastStepData?['opened_app'] == true &&
                lastStepData?['app_name'] != null) {
              replyText = 'Opening ${lastStepData!['app_name']}.';
            } else {
              replyText = 'Done.';
            }
            setState(() {
              _orbState =
                  status == 'ok' ? BeruOrbState.executing : BeruOrbState.error;
              _assistantReply = replyText;
            });
            _syncVoiceMode();
            _addActivity('Command', _assistantReply);
            Timer(const Duration(seconds: 2), () {
              if (mounted) {
                setState(() => _orbState = BeruOrbState.idle);
                _syncVoiceMode();
              }
            });
          }
          break;
        case 'clipboard_push':
          _clipboardAction.handleIncomingClipboardPush(msg);
          final clipText = msg['text']?.toString();
          if (clipText != null && clipText.isNotEmpty) {
            Clipboard.setData(ClipboardData(text: clipText));
            _addActivity('Clipboard', 'Synced from paired device');
          }
          break;
        case 'file_ready':
          _handleIncomingFileReady(msg);
          break;
        case 'file_ack':
          _handleFileAck(msg);
          break;
        case 'handover_request':
          _handoverClient.handleHandoverRequest(msg);
          final hoId = msg['handover_id']?.toString();
          if (hoId != null && hoId.isNotEmpty) {
            _handoverClient.acceptHandover(hoId);
          }
          break;
        case 'handover_state':
          _handoverClient.handleHandoverState(msg);
          final stateObj = msg['state'] as Map<String, dynamic>?;
          final url = stateObj?['url']?.toString();
          if (url != null && url.isNotEmpty) {
            _nativeBridge.openUrl(url);
          }
          break;
        case 'execute':
          _handleExecuteCommand(msg);
          break;
        case 'screen_mirror_request':
          _promptMirrorConsent(
            sessionId: (msg['session_id'] ?? '').toString(),
            peerName: (msg['viewer_name'] ?? 'Windows PC').toString(),
            remoteViewerInitiated: true,
          );
          break;
        case 'screen_mirror_status':
          final mirrorStatus = (msg['status'] ?? '').toString();
          final sid = (msg['session_id'] ?? '').toString();
          if (mirrorStatus == 'active' && sid.isNotEmpty) {
            final peer = (msg['viewer_name'] ?? _mirrorPeerName).toString();
            if (!_screenMirrorActive && _mirrorSessionId == null) {
              // Phone-initiated request acknowledged by Hub
              _beginLocalScreenMirrorCapture(sessionId: sid, peerName: peer);
            }
          } else if (mirrorStatus == 'declined' ||
              mirrorStatus == 'stopped' ||
              mirrorStatus == 'revoked' ||
              mirrorStatus == 'offline' ||
              mirrorStatus == 'rejected') {
            if (_screenMirrorActive || _mirrorSessionId == sid) {
              _stopScreenMirror(reason: mirrorStatus, notifyPeer: false);
            }
            final err = msg['error']?.toString();
            if (err != null && err.isNotEmpty) {
              _showSnack(err);
            }
          }
          break;
        case 'screen_mirror_answer':
          final sid = (msg['session_id'] ?? '').toString();
          final sdp = (msg['sdp'] ?? '').toString();
          if (_screenMirrorActive && sid == _mirrorSessionId && sdp.isNotEmpty) {
            _nativeBridge.handleScreenMirrorAnswer(sessionId: sid, sdp: sdp);
          }
          break;
        case 'screen_mirror_ice':
          final sid = (msg['session_id'] ?? '').toString();
          final cand = (msg['candidate'] ?? '').toString();
          if (_screenMirrorActive && sid == _mirrorSessionId && cand.isNotEmpty) {
            _nativeBridge.addScreenMirrorIceCandidate(
              sessionId: sid,
              candidate: cand,
              sdpMid: msg['sdpMid']?.toString(),
              sdpMLineIndex: int.tryParse('${msg['sdpMLineIndex'] ?? 0}') ?? 0,
            );
          }
          break;
        case 'screen_mirror_stop':
          final reason = (msg['reason'] ?? 'peer_stopped').toString();
          _stopScreenMirror(reason: reason, notifyPeer: false);
          _showSnack('Screen sharing stopped.');
          break;
      }
    } catch (_) {}
  }

  Future<void> _handleRemoteNotificationAction(Map<String, dynamic> msg) async {
    final id = (msg['notification_id'] ?? '').toString();
    final action = (msg['action'] ?? 'dismiss').toString();
    final replyText = (msg['reply_text'] ?? '').toString();
    bool ok = false;
    if (action == 'reply') {
      ok = await _nativeBridge.replyToNotification(id, replyText);
    } else if (action == 'dismiss') {
      ok = await _nativeBridge.dismissNotification(id);
    }
    _channel?.sink.add(jsonEncode({
      'type': 'notification_action_result',
      'notification_id': id,
      'status': ok ? 'ok' : 'expired',
      'error': ok ? null : 'NOTIFICATION_EXPIRED',
    }));
  }

  Future<void> _handleRemoteCallAction(Map<String, dynamic> msg) async {
    final callId = (msg['call_id'] ?? '').toString();
    final action = (msg['action'] ?? '').toString();
    final res =
        await _nativeBridge.executeSkillAction(action, {'call_id': callId});
    _channel?.sink.add(jsonEncode({
      'type': 'call_action_result',
      'call_id': callId,
      'status': res['status'],
      'error': res['error'],
    }));
  }

  Future<void> _syncPendingTransfers() async {
    if (_hubUrl.isEmpty || _deviceToken.isEmpty) return;
    try {
      final res = await http.get(
        Uri.parse('$_hubUrl/transfer/pending'),
        headers: {'Authorization': 'Bearer $_deviceToken'},
      ).timeout(const Duration(seconds: 5));
      if (res.statusCode == 200) {
        final list =
            List<dynamic>.from(jsonDecode(res.body)['transfers'] ?? []);
        for (final raw in list) {
          if (raw is Map) {
            await _handleIncomingFileReady(Map<String, dynamic>.from(raw));
          }
        }
      }
    } catch (_) {}
  }

  Future<void> _handleIncomingFileReady(Map<String, dynamic> msg) async {
    if (_hubUrl.isEmpty || _deviceToken.isEmpty) return;
    final transferId = (msg['transfer_id'] ?? '').toString();
    final fileName = (msg['name'] ?? 'file').toString();
    if (transferId.isEmpty || _handledTransferIds.contains(transferId)) return;
    _handledTransferIds.add(transferId);

    if (mounted) {
      setState(() {
        _recentTransfers.insert(0, {
          'id': transferId,
          'name': fileName,
          'status': 'Receiving',
          'detail': 'Downloading from PC...',
        });
      });
    }

    try {
      final transferClient = MobileTransferClient(
        hubBaseUrl: _hubUrl,
        deviceToken: _deviceToken,
      );
      final file = await transferClient.downloadAndVerifyFile(
        transferId: transferId,
        expectedSha256: (msg['sha256'] ?? '').toString(),
        fileName: fileName,
        mimeType: msg['mime']?.toString(),
      );
      final savedName = file.uri.pathSegments.isNotEmpty
          ? file.uri.pathSegments.last
          : fileName;
      if (mounted) {
        setState(() {
          final idx =
              _recentTransfers.indexWhere((t) => t['id'] == transferId);
          final entry = {
            'id': transferId,
            'name': savedName,
            'direction': 'received',
            'status': 'Received',
            'detail': file.path,
            'path': file.path,
          };
          if (idx >= 0) {
            _recentTransfers[idx] = entry;
          } else {
            _recentTransfers.insert(0, entry);
          }
        });
      }
      _addActivity('File Received', '$savedName saved to ${file.path}');
      _showSnack('Received $savedName');
      await _nativeBridge.showFileNotification(
        title: 'File received',
        body: '$savedName saved to Downloads/OneBridge',
      );
    } catch (e) {
      _handledTransferIds.remove(transferId);
      if (mounted) {
        setState(() {
          final idx =
              _recentTransfers.indexWhere((t) => t['id'] == transferId);
          final entry = {
            'id': transferId,
            'name': fileName,
            'status': 'Failed',
            'detail': e.toString(),
          };
          if (idx >= 0) {
            _recentTransfers[idx] = entry;
          } else {
            _recentTransfers.insert(0, entry);
          }
        });
      }
      _addActivity('File Transfer Failed', e.toString());
      _showSnack('Failed to receive $fileName');
    }
  }

  void _handleFileAck(Map<String, dynamic> msg) {
    final transferId = (msg['transfer_id'] ?? '').toString();
    if (transferId.isEmpty) return;
    String fileName = 'File';
    if (mounted) {
      setState(() {
        final idx = _recentTransfers.indexWhere((t) => t['id'] == transferId);
        if (idx >= 0) {
          fileName = (_recentTransfers[idx]['name'] ?? 'File').toString();
          _recentTransfers[idx] = {
            ..._recentTransfers[idx],
            'direction': 'sent',
            'status': 'Delivered',
            'detail': 'Delivered to PC',
          };
        }
      });
    }
    _addActivity('File Delivered', '$fileName delivered to PC');
    _showSnack('$fileName delivered to PC');
    _nativeBridge.showFileNotification(
      title: 'File delivered',
      body: '$fileName delivered to PC',
    );
  }

  Future<void> _pickAndUploadFileToPc() async {
    if (_hubUrl.isEmpty || _deviceToken.isEmpty) {
      _showSnack('Pair with Hub first.');
      return;
    }
    final pickedPath = await _nativeBridge.pickFilePath();
    if (pickedPath == null || pickedPath.isEmpty || !mounted) return;
    final file = File(pickedPath);
    final fileName =
        file.uri.pathSegments.isNotEmpty ? file.uri.pathSegments.last : 'file';

    final pcDevice = _onlineDevices.firstWhere(
      (d) => d['platform'] == 'windows',
      orElse: () => <String, dynamic>{},
    );
    final pcOnline = pcDevice.isNotEmpty;
    final pcName =
        pcOnline ? (pcDevice['name'] ?? 'Windows PC').toString() : 'Windows PC';

    setState(() {
      _recentTransfers.insert(0, {
        'name': fileName,
        'status': 'Sending',
        'detail': 'Uploading to $pcName...',
      });
    });

    final transferClient = MobileTransferClient(
      hubBaseUrl: _hubUrl,
      deviceToken: _deviceToken,
    );

    final ok = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => SendFilesScreen(
          targetDeviceName: pcName,
          fileName: fileName,
          pcOnline: pcOnline,
          performUpload: (onProgress) async {
            try {
              final transferId = await transferClient.uploadFile(
                file: file,
                toDevice: 'windows',
                onProgress: onProgress,
              );
              if (!mounted) return;
              setState(() {
                if (_recentTransfers.isNotEmpty &&
                    _recentTransfers.first['name'] == fileName) {
                  _recentTransfers[0] = {
                    'id': transferId,
                    'name': fileName,
                    'direction': 'sent',
                    'status': 'Sent',
                    'detail': 'To $pcName',
                    'path': pickedPath,
                  };
                }
              });
              _addActivity('File Sent', '$fileName sent to $pcName');
            } catch (e) {
              if (mounted) {
                setState(() {
                  if (_recentTransfers.isNotEmpty &&
                      _recentTransfers.first['name'] == fileName) {
                    _recentTransfers[0] = {
                      'name': fileName,
                      'status': 'Failed',
                      'detail': e.toString(),
                    };
                  }
                });
              }
              rethrow;
            }
          },
        ),
      ),
    );
    if (ok == true && mounted) {
      _showSnack('Sent $fileName to $pcName');
    }
  }

  Future<void> _pushLocalClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text ?? '';
    if (text.isEmpty) {
      _showSnack('Clipboard is empty');
      return;
    }
    _clipboardAction.pushCurrentClipboard(text);
    _addActivity('Clipboard', 'Pushed to paired devices');
  }

  Future<void> _handleExecuteCommand(Map<String, dynamic> msg) async {
    final cmdId = msg['command_id'].toString();
    final action = msg['action'].toString();
    final params = Map<String, dynamic>.from(msg['params'] as Map? ?? {});

    if (!_fileAccessEnabled &&
        (action == 'find_file' || action == 'send_file')) {
      const denied = {
        'status': 'error',
        'outcome': 'permission_missing',
        'error': 'File access is disabled on phone',
      };
      _addActivity('Blocked $action', 'File access disabled');
      _channel?.sink.add(jsonEncode({
        'type': 'result',
        'command_id': cmdId,
        'status': denied['status'],
        'outcome': denied['outcome'],
        'error': denied['error'],
        'data': {'status': 'permission_missing', 'missing': 'File access'},
      }));
      return;
    }

    final res = await _nativeBridge.executeSkillAction(action, params);
    _addActivity('Executed $action', res['status'].toString());
    _channel?.sink.add(jsonEncode({
      'type': 'result',
      'command_id': cmdId,
      'status': res['status'],
      if (res['outcome'] != null) 'outcome': res['outcome'],
      if (res['error'] != null) 'error': res['error'],
      'data': res['result'] ?? {},
    }));
  }

  void _handleNativeEvent(Map<String, dynamic> event) {
    final evtType = event['event_type']?.toString();
    if (evtType == 'tap_to_talk' || evtType == 'wake_word') {
      _openVoiceMode(startListening: true);
      return;
    }
    if (evtType == 'open_tab') {
      final tab = event['tab']?.toString();
      if (mounted && tab == 'devices') {
        setState(() => _tabIndex = 2);
      } else if (mounted && tab == 'files') {
        setState(() => _tabIndex = 1);
      }
      return;
    }
    if (evtType == 'service_disconnect') {
      _disconnectWebSocket();
      _addActivity('Connection', 'Disconnected from notification');
      return;
    }
    if (evtType == 'screen_mirror_stopped' || evtType == 'screen_mirror_error') {
      final sid = (event['session_id'] ?? _mirrorSessionId ?? '').toString();
      final reason = (event['reason'] ?? 'stopped').toString();
      if (_screenMirrorActive || (_mirrorSessionId != null && _mirrorSessionId == sid)) {
        _stopScreenMirror(reason: reason, notifyPeer: true, callNativeStop: false);
      }
      if (evtType == 'screen_mirror_error') {
        _showSnack('Screen mirroring error: ${event['error'] ?? 'stopped'}');
      }
      return;
    }
    if (_channel == null || _connectionStatus != 'connected') return;

    if (evtType == 'screen_mirror_offer') {
      final sid = (event['session_id'] ?? _mirrorSessionId ?? '').toString();
      if (_screenMirrorActive && sid.isNotEmpty) {
        _channel!.sink.add(jsonEncode({
          'type': 'screen_mirror_offer',
          'session_id': sid,
          'sdp': (event['sdp'] ?? '').toString(),
          'view_only': true,
        }));
      }
      return;
    }
    if (evtType == 'screen_mirror_ice') {
      final sid = (event['session_id'] ?? _mirrorSessionId ?? '').toString();
      if (_screenMirrorActive && sid.isNotEmpty) {
        _channel!.sink.add(jsonEncode({
          'type': 'screen_mirror_ice',
          'session_id': sid,
          'candidate': (event['candidate'] ?? '').toString(),
          'sdpMid': event['sdpMid'],
          'sdpMLineIndex': event['sdpMLineIndex'] ?? 0,
        }));
      }
      return;
    }

    if (evtType == 'notification_posted' ||
        evtType == 'notification_removed' ||
        evtType == 'call_state') {
      if (evtType == 'notification_posted' && !_shareNotifications) {
        return;
      }
      final outbound = Map<String, dynamic>.from(event);
      outbound['type'] = evtType;
      outbound.remove('event_type');
      _channel!.sink.add(jsonEncode(outbound));
    }
  }

  Future<void> _promptMirrorConsent({
    required String sessionId,
    required String peerName,
    required bool remoteViewerInitiated,
    String? viewerDeviceId,
  }) async {
    if (!mounted || _mirrorConsentOpen) return;
    _mirrorConsentOpen = true;
    final cleanPeer = peerName.trim().isNotEmpty ? peerName.trim() : 'Windows PC';

    final accepted = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => AlertDialog(
            title: const Text('Share screen (View-only)?'),
            content: Text(
              'Allow $cleanPeer to view your phone screen over local Wi-Fi?\n\n'
              'View-only mode — your PC cannot tap, swipe, or control this phone. '
              'You can stop sharing anytime.',
            ),
            actions: [
              TextButton(
                key: const ValueKey('mirror_consent_decline_btn'),
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('Decline'),
              ),
              ElevatedButton(
                key: const ValueKey('mirror_consent_allow_btn'),
                onPressed: () => Navigator.of(ctx).pop(true),
                child: const Text('Allow & share'),
              ),
            ],
          ),
        ) ??
        false;
    _mirrorConsentOpen = false;
    if (!mounted) return;

    if (!accepted) {
      if (remoteViewerInitiated && sessionId.isNotEmpty) {
        _channel?.sink.add(jsonEncode({
          'type': 'screen_mirror_response',
          'session_id': sessionId,
          'accepted': false,
        }));
      }
      setState(() {
        _screenMirrorActive = false;
        _mirrorSessionId = null;
      });
      return;
    }

    if (remoteViewerInitiated) {
      _channel?.sink.add(jsonEncode({
        'type': 'screen_mirror_response',
        'session_id': sessionId,
        'accepted': true,
      }));
      await _beginLocalScreenMirrorCapture(
        sessionId: sessionId,
        peerName: cleanPeer,
      );
    } else {
      final targetPcId = (viewerDeviceId ?? '').trim();
      setState(() => _mirrorPeerName = cleanPeer);
      if (widget.initialOnlineDevicesForTest != null) {
        // Test-mode path without live WebSocket channel
        await _beginLocalScreenMirrorCapture(
          sessionId: 'sm-local-test',
          peerName: cleanPeer,
        );
      } else {
        _channel?.sink.add(jsonEncode({
          'type': 'screen_mirror_request',
          if (targetPcId.isNotEmpty) 'target_device_id': targetPcId,
        }));
      }
    }
  }

  Future<void> _beginLocalScreenMirrorCapture({
    required String sessionId,
    required String peerName,
  }) async {
    setState(() {
      _screenMirrorActive = true;
      _mirrorSessionId = sessionId;
      _mirrorPeerName = peerName;
    });

    final started = await _nativeBridge.startScreenMirror(
      sessionId: sessionId,
      peerName: peerName,
    );
    if (!mounted) return;
    if (!started) {
      _stopScreenMirror(
        reason: 'os_permission_denied',
        notifyPeer: true,
        callNativeStop: false,
      );
      _showSnack('Screen capture permission was not granted.');
      return;
    }
    _addActivity('Mirror', 'Sharing screen (view-only) with $peerName');
  }

  void _stopScreenMirror({
    String reason = 'user_stopped',
    bool notifyPeer = true,
    bool callNativeStop = true,
  }) {
    final prevSid = _mirrorSessionId;
    final wasActive = _screenMirrorActive || prevSid != null;
    if (callNativeStop) {
      _nativeBridge.stopScreenMirror(reason: reason);
    }
    if (notifyPeer && prevSid != null && prevSid.isNotEmpty) {
      try {
        _channel?.sink.add(jsonEncode({
          'type': 'screen_mirror_stop',
          'session_id': prevSid,
          'reason': reason,
        }));
      } catch (_) {}
    }
    if (wasActive && mounted) {
      setState(() {
        _screenMirrorActive = false;
        _mirrorSessionId = null;
      });
    } else {
      _screenMirrorActive = false;
      _mirrorSessionId = null;
    }
  }

  Widget _buildMirrorPrivacyBanner(BeruPalette palette) {
    final bgColor = palette.terracotta;
    return Material(
      key: const ValueKey('screen_mirror_privacy_banner'),
      color: bgColor,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        child: Row(
          children: [
            const Icon(
              Icons.cast_connected_rounded,
              color: Colors.white,
              size: 18,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Sharing screen (View-only) with $_mirrorPeerName',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 8),
            TextButton(
              key: const ValueKey('screen_mirror_stop_btn'),
              onPressed: () => _stopScreenMirror(reason: 'user_stopped'),
              style: TextButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: bgColor,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                minimumSize: const Size(0, 30),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text(
                'Stop',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // --- Voice & Command Actions ---

  void _syncVoiceMode() {
    if (_disposing) return;
    _voiceModeNotifier.value = VoiceModeViewState(
      orbState: _orbState,
      liveTranscript: _liveTranscript,
      assistantReply: _assistantReply,
      connectionStatus: _connectionStatus,
      languageLabel: _speechLanguageLabel(_speechLanguage),
      pendingConfirm: _pendingConfirm,
    );
  }

  void _handleVoiceModeClosed() {
    _voiceModeOpen = false;
    _voiceTogglePending = false;
    if (_disposing) return;
    if (_voiceClient != null && _voiceClient!.isBusy) {
      _wakeWordService.endPushToTalk();
      _voiceClient!.onStateChange = null;
      _voiceClient!.cancelSession();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_disposing) {
          setState(() => _orbState = BeruOrbState.idle);
          _syncVoiceMode();
        }
      });
    }
  }

  Future<void> _openVoiceMode({bool startListening = true}) async {
    if (_deviceToken.isEmpty || _hubUrl.isEmpty) {
      _showSnack('Connect and pair with Hub first.');
      return;
    }
    _syncVoiceMode();
    if (!_voiceModeOpen) {
      _voiceModeOpen = true;
      Navigator.of(context)
          .push(
            PageRouteBuilder<void>(
              fullscreenDialog: true,
              transitionDuration: const Duration(milliseconds: 260),
              reverseTransitionDuration: const Duration(milliseconds: 220),
              pageBuilder: (_, __, ___) => VoiceModeScreen(
                stateListenable: _voiceModeNotifier,
                onOrbTap: _toggleVoiceOrb,
                onSuggestionTap: (phrase) => _submitTextCommand(phrase),
                onConfirmPending: _confirmPending,
                onCancelPending: _cancelPending,
                onDismiss: _handleVoiceModeClosed,
              ),
              transitionsBuilder: (_, animation, __, child) {
                final curved = CurvedAnimation(
                    parent: animation, curve: Curves.easeOutCubic);
                return FadeTransition(
                  opacity: curved,
                  child: SlideTransition(
                    position: Tween<Offset>(
                      begin: const Offset(0.0, 0.08),
                      end: Offset.zero,
                    ).animate(curved),
                    child: child,
                  ),
                );
              },
            ),
          )
          .whenComplete(_handleVoiceModeClosed);
    }
    if (startListening && (_voiceClient == null || !_voiceClient!.isBusy)) {
      await _toggleVoiceOrb();
    }
  }

  Future<void> _toggleVoiceOrb() async {
    if (_deviceToken.isEmpty || _hubUrl.isEmpty) {
      _showSnack('Connect and pair with Hub first.');
      return;
    }

    if (_voiceClient != null && _voiceClient!.isBusy) {
      _voiceTogglePending = false;
      _wakeWordService.endPushToTalk();
      _voiceClient!.endSession();
      if (_voiceClient!.inSession) {
        setState(() => _orbState = BeruOrbState.transcribing);
      } else {
        setState(() => _orbState = BeruOrbState.idle);
      }
      _syncVoiceMode();
      return;
    }

    if (_voiceTogglePending) return;
    _voiceTogglePending = true;
    try {
      final micOk = await _nativeBridge.requestMicrophonePermission();
      unawaited(_refreshPermissions());
      if (!micOk) {
        if (mounted) {
          setState(() {
            _orbState = BeruOrbState.error;
            _assistantReply =
                'Microphone permission is required for voice commands.';
          });
          _syncVoiceMode();
          _showSnack('Grant Microphone permission to record voice.');
        }
        return;
      }
      if (!_voiceModeOpen) return;

      _wakeWordService.beginPushToTalk(source: 'orb');
      _voiceClient = BeruVoiceClient(
        hubBaseUrl: _hubUrl,
        deviceToken: _deviceToken,
        audioCapture: _audioCapture,
        ttsPlayer: _ttsPlayer,
      )
        ..onStateChange = (st) {
          if (!mounted) return;
          setState(() {
            if (st == 'listening' || st == 'listening_reply') {
              _orbState = BeruOrbState.listening;
            } else if (st == 'thinking') {
              _orbState = BeruOrbState.thinking;
            } else if (st == 'speaking') {
              _orbState = BeruOrbState.speaking;
            } else if (st.startsWith('error')) {
              _orbState = BeruOrbState.error;
              final detail =
                  st.startsWith('error:') ? st.substring(6).trim() : '';
              _assistantReply = detail.isNotEmpty
                  ? detail
                  : 'Didn\'t catch that.';
            } else {
              _orbState = BeruOrbState.idle;
            }
          });
          _syncVoiceMode();
        }
        ..onTranscript = (text, isFinal) {
          if (!mounted) return;
          setState(() {
            _liveTranscript = text;
            if (isFinal) _addActivity('You said', text);
          });
          _syncVoiceMode();
        }
        ..onReply = (text, _, __) {
          if (!mounted) return;
          setState(() => _assistantReply = text);
          _syncVoiceMode();
          _addActivity('OneBridge', text);
        };

      setState(() {
        _orbState = BeruOrbState.listening;
        _liveTranscript = '';
      });
      _syncVoiceMode();
      await _voiceClient!.startVoiceSession(
        mode: 'push_to_talk',
        tts: 'client',
        language: _speechLanguage,
      );
    } finally {
      _voiceTogglePending = false;
    }
  }

  String _normalizeSpeechLanguage(String? raw) {
    final low = (raw ?? 'auto').trim().toLowerCase();
    if (low == 'en' || low == 'hi' || low == 'te') return low;
    return 'auto';
  }

  String _speechLanguageLabel(String code) {
    switch (_normalizeSpeechLanguage(code)) {
      case 'en':
        return 'English';
      case 'hi':
        return 'Hindi';
      case 'te':
        return 'Telugu';
      default:
        return 'Auto (EN / HI / TE)';
    }
  }

  Future<void> _setSpeechLanguage(String code) async {
    final clean = _normalizeSpeechLanguage(code);
    await _storage.write(key: 'speech_language', value: clean);
    _voiceClient?.updateSpeechLanguage(clean);
    if (!mounted) return;
    setState(() => _speechLanguage = clean);
    if (_hubUrl.isNotEmpty && _deviceToken.isNotEmpty) {
      try {
        await http.put(
          Uri.parse('$_hubUrl/personalization/preferences'),
          headers: {
            'Authorization': 'Bearer $_deviceToken',
            'Content-Type': 'application/json',
          },
          body: jsonEncode({'key': 'speech_language', 'value': clean}),
        );
      } catch (_) {}
    }
  }

  void _showSpeechLanguageSheet(BeruPalette palette) {
    const options = [
      ('auto', 'Auto (EN / HI / TE)', 'Mixed English, Hinglish, and Tenglish commands'),
      ('en', 'English', 'Bias transcription to English'),
      ('hi', 'Hindi', 'Hindi & Hinglish commands'),
      ('te', 'Telugu', 'Telugu & Tenglish commands'),
    ];
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: palette.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 18, 20, 8),
              child: Text(
                'Speech recognition language',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
              ),
            ),
            for (final opt in options)
              ListTile(
                title: Text(opt.$2, style: const TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text(
                  opt.$3,
                  style: TextStyle(color: palette.textSecondary, fontSize: 12),
                ),
                trailing: _speechLanguage == opt.$1
                    ? Icon(Icons.check_circle_rounded, color: palette.accent)
                    : null,
                onTap: () async {
                  Navigator.pop(ctx);
                  await _setSpeechLanguage(opt.$1);
                },
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Future<void> _submitTextCommand([String? overrideText]) async {
    final text = (overrideText ?? _commandController.text).trim();
    if (text.isEmpty || _deviceToken.isEmpty) return;
    if (overrideText == null) {
      _commandController.clear();
    } else {
      setState(() => _liveTranscript = text);
    }
    _addActivity('You', text);
    setState(() => _orbState = BeruOrbState.thinking);
    _syncVoiceMode();

    if (_channel != null && _connectionStatus == 'connected') {
      _channel!.sink.add(jsonEncode({'type': 'text_command', 'text': text}));
      return;
    }

    try {
      final res = await http.post(
        Uri.parse('$_hubUrl/command/text'),
        headers: {
          'Authorization': 'Bearer $_deviceToken',
          'Content-Type': 'application/json'
        },
        body: jsonEncode({'text': text}),
      );
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final st = data['status']?.toString();
        if (st == 'confirm_required') {
          final intentMap =
              Map<String, dynamic>.from(data['intent'] as Map? ?? {});
          setState(() {
            _orbState = BeruOrbState.confirming;
            _pendingConfirm = PendingConfirmationItem(
              confirmationId: data['confirmation_id'].toString(),
              skill: (intentMap['skill'] ?? '').toString(),
              level: (data['confirmation_level'] ?? 'hard').toString(),
              target: (intentMap['target'] ?? 'self').toString(),
              params:
                  Map<String, dynamic>.from(intentMap['params'] as Map? ?? {}),
              prompt: (data['prompt'] ?? '').toString(),
            );
          });
          _syncVoiceMode();
        } else if (st == 'clarify') {
          setState(() {
            _orbState = BeruOrbState.idle;
            _assistantReply = (data['question'] ?? '').toString();
          });
          _syncVoiceMode();
        } else {
          setState(() {
            _orbState =
                st == 'executed' ? BeruOrbState.executing : BeruOrbState.error;
            _assistantReply = st == 'executed'
                ? 'Action completed'
                : (data['error'] ?? 'Could not execute').toString();
          });
          _syncVoiceMode();
        }
      }
    } catch (e) {
      setState(() {
        _orbState = BeruOrbState.error;
        _assistantReply = 'Hub unreachable: $e';
      });
      _syncVoiceMode();
    }
  }

  void _confirmPending() {
    final item = _pendingConfirm;
    if (item == null) return;
    setState(() {
      _pendingConfirm = null;
      _orbState = BeruOrbState.executing;
    });
    _syncVoiceMode();
    if (_channel != null && _connectionStatus == 'connected') {
      _channel!.sink.add(jsonEncode(
          {'type': 'confirm', 'confirmation_id': item.confirmationId}));
    } else {
      http.post(
        Uri.parse('$_hubUrl/command/confirm'),
        headers: {
          'Authorization': 'Bearer $_deviceToken',
          'Content-Type': 'application/json'
        },
        body: jsonEncode({'confirmation_id': item.confirmationId}),
      );
    }
  }

  void _cancelPending() {
    final item = _pendingConfirm;
    if (item == null) return;
    setState(() {
      _pendingConfirm = null;
      _orbState = BeruOrbState.idle;
      _assistantReply =
          item.skill == 'send_sms' ? 'SMS cancelled.' : 'Cancelled.';
    });
    _syncVoiceMode();
    if (_channel != null && _connectionStatus == 'connected') {
      _channel!.sink.add(jsonEncode(
          {'type': 'cancel', 'confirmation_id': item.confirmationId}));
    }
  }

  void _sendCommandToDevice(String target, String action) {
    if (_channel == null || _connectionStatus != 'connected') {
      _showSnack('Not connected to hub');
      return;
    }
    final cmdId = const Uuid().v4();
    _pendingCommandId = cmdId;
    setState(() => _commandStatus = 'sending...');
    _commandTimeoutTimer?.cancel();
    _commandTimeoutTimer = Timer(const Duration(seconds: 10), () {
      if (_pendingCommandId == cmdId && _commandStatus == 'sending...') {
        setState(() => _commandStatus = 'timeout');
      }
    });
    _channel!.sink.add(jsonEncode({
      'type': 'command',
      'id': cmdId,
      'target': target,
      'action': action,
      'params': {},
    }));
  }

  Future<PairingAttemptResult> _submitPairingPayload(String raw) async {
    final parsed = parseQrPairingPayload(raw, _hubUrl);
    final targetHub = parsed.hubUrl.isNotEmpty ? parsed.hubUrl : _hubUrl;
    if (targetHub.isEmpty) {
      return const PairingAttemptResult.networkError(
          'Set a valid Hub URL in Settings before pairing.');
    }

    if (parsed.hostDeviceId.isNotEmpty && _deviceToken.isNotEmpty) {
      final alreadyPairedHost = _onlineDevices.firstWhere(
        (d) => d['id'] == parsed.hostDeviceId,
        orElse: () => <String, dynamic>{},
      );
      if (alreadyPairedHost.isNotEmpty) {
        final hostName = (alreadyPairedHost['name'] ?? 'Windows PC').toString();
        return PairingAttemptResult.alreadyPaired(
            'Already paired with $hostName.');
      }
    }

    final sessionToFulfill = parsed.sessionId.isNotEmpty
        ? parsed.sessionId
        : (parsed.code.length == 8 && _deviceToken.isNotEmpty
            ? parsed.code
            : '');

    if (sessionToFulfill.isNotEmpty) {
      if (_deviceToken.isEmpty) {
        return const PairingAttemptResult.invalidQr(
            'Register this phone first, then scan Desktop QR.');
      }
      try {
        final res = await http
            .post(
              Uri.parse('$targetHub/pair/fulfill-desktop'),
              headers: {
                'Authorization': 'Bearer $_deviceToken',
                'Content-Type': 'application/json',
              },
              body: jsonEncode({'session_id': sessionToFulfill}),
            )
            .timeout(const Duration(seconds: 6));
        if (res.statusCode == 200) {
          final data = jsonDecode(res.body);
          final name = (data['device_name'] ?? 'Windows PC').toString();
          return PairingAttemptResult.success('Connected to $name');
        }
        final detail = _extractHubError(res.body, res.statusCode);
        if (res.statusCode == 409) {
          return PairingAttemptResult.alreadyPaired(detail);
        }
        if (res.statusCode == 404 ||
            detail.toLowerCase().contains('expired')) {
          return const PairingAttemptResult.expiredCode();
        }
        return PairingAttemptResult.invalidQr(detail);
      } catch (_) {
        return const PairingAttemptResult.networkError(
            'Could not reach OneBridge Hub on your Wi-Fi network.');
      }
    }

    final code = parsed.code.trim().toUpperCase();
    if (RegExp(r'^[A-Z0-9]{4,16}$').hasMatch(code)) {
      return _pairWithCodeOutcome(targetHub, code);
    }

    return const PairingAttemptResult.invalidQr(
        'Scan the OneBridge QR shown on your Windows PC.');
  }

  Future<void> _pairViaQrScanner() async {
    final paired = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => PairingScannerScreen(
          nativeBridge: _nativeBridge,
          onSubmitPairing: _submitPairingPayload,
        ),
      ),
    );
    if (paired == true && mounted) {
      _refreshAll();
    }
  }

  Future<void> _fetchAlertsAndQuota() async {
    if (_deviceToken.isEmpty || _hubUrl.isEmpty) return;
    final headers = {'Authorization': 'Bearer $_deviceToken'};
    try {
      final nRes =
          await http.get(Uri.parse('$_hubUrl/notifications'), headers: headers);
      if (nRes.statusCode == 200) {
        final list = List<Map<String, dynamic>>.from(
            jsonDecode(nRes.body)['notifications'] ?? []);
        if (mounted) {
          setState(() {
            _notifications
              ..clear()
              ..addAll(list);
          });
        }
      }
      final aRes = await http.get(Uri.parse('$_hubUrl/notifications/allowlist'),
          headers: headers);
      if (aRes.statusCode == 200) {
        if (mounted) {
          setState(() => _allowlistPackages =
              List<String>.from(jsonDecode(aRes.body)['packages'] ?? []));
        }
      }
      final qRes =
          await http.get(Uri.parse('$_hubUrl/sms/quota'), headers: headers);
      if (qRes.statusCode == 200) {
        if (mounted) {
          setState(() => _smsQuota =
              Map<String, dynamic>.from(jsonDecode(qRes.body)['quota'] ?? {}));
        }
      }
      await _syncPendingTransfers();
    } catch (_) {}
  }

  Future<void> _actOnNotification(String notifId, String action,
      {String? replyText}) async {
    try {
      final res = await http.post(
        Uri.parse('$_hubUrl/notifications/$notifId/action'),
        headers: {
          'Authorization': 'Bearer $_deviceToken',
          'Content-Type': 'application/json'
        },
        body: jsonEncode({'action': action, 'reply_text': replyText}),
      );
      if (res.statusCode != 200) {
        _showSnack('Notification no longer active on phone');
        setState(() => _notifications.removeWhere((n) => n['id'] == notifId));
      } else if (action == 'dismiss') {
        setState(() => _notifications.removeWhere((n) => n['id'] == notifId));
      } else {
        _showSnack('Reply sent');
      }
    } catch (e) {
      _showSnack('Failed to relay action: $e');
    }
  }

  Future<void> _actOnCall(String action) async {
    final callId = _activeCall?['call_id']?.toString();
    try {
      final res = await http.post(
        Uri.parse(
            '$_hubUrl/calls/$action${callId != null ? '?call_id=$callId' : ''}'),
        headers: {'Authorization': 'Bearer $_deviceToken'},
      );
      if (res.statusCode != 200) {
        _showSnack('Call already ended on device');
        setState(() => _activeCall = null);
      }
    } catch (_) {
      _showSnack('Could not reach Hub');
    }
  }

  Future<void> _revokeDevice(String devId, String name) async {
    final res = await http.delete(
      Uri.parse('$_hubUrl/devices/$devId'),
      headers: {'Authorization': 'Bearer $_deviceToken'},
    );
    if (res.statusCode == 200 || res.statusCode == 204) {
      _showSnack('Revoked $name');
    } else {
      _showSnack('Revoke failed: ${res.body}');
    }
  }

  Future<void> _refreshAll() async {
    if (_isRefreshing) return;
    setState(() => _isRefreshing = true);
    try {
      if (_connectionStatus != 'connected' && _deviceToken.isNotEmpty) {
        _connectWebSocket();
      }
      await _refreshPermissions();
      await _fetchAlertsAndQuota()
          .timeout(const Duration(seconds: 5), onTimeout: () {});
      await Future.delayed(const Duration(milliseconds: 350));
    } finally {
      if (mounted) setState(() => _isRefreshing = false);
    }
  }

  void _addActivity(String title, String detail) {
    setState(() {
      _recentActivity.insert(0, {'title': title, 'detail': detail});
      if (_recentActivity.length > 20) _recentActivity.removeLast();
    });
  }

  void _showSnack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    final palette = BeruPalette.of(context);

    if (_initializing) {
      return const Scaffold(
        body: Center(child: BeruEmberSpinner(size: 36)),
      );
    }

    if (_deviceRevoked) {
      return Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.gpp_bad_outlined,
                        size: 48, color: palette.terracotta),
                    const SizedBox(height: 16),
                    Text('Device Revoked',
                        style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 8),
                    Text(
                      'This device has been disconnected by the Hub administrator.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: palette.textSecondary),
                    ),
                    const SizedBox(height: 20),
                    ElevatedButton(
                      onPressed: () => setState(() => _deviceRevoked = false),
                      child: const Text('Pair Again as New Device'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    if (_deviceToken.isEmpty) {
      return OnboardingScreen(
        initialHubUrl: _hubUrl,
        strings: _strings,
        nativeBridge: _nativeBridge,
        onSaveHubUrl: _saveHubUrl,
        onRegisterFirst: _registerFirstDevice,
        onPairWithCode: _pairWithCode,
        onScanQr: _scanQr,
        onComplete: () => setState(() {}),
      );
    }

    final statusColor = _connectionStatus == 'connected'
        ? palette.sage
        : (_connectionStatus == 'reconnecting'
            ? palette.amber
            : palette.terracotta);

    return PopScope(
      canPop: _tabIndex == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _tabIndex != 0) {
          setState(() => _tabIndex = 0);
        }
      },
      child: Scaffold(
        extendBody: true,
        appBar: AppBar(
          title: Row(
            children: [
              const OneBridgeBrandMark(size: 28),
              const SizedBox(width: 9),
              Text(_strings.appTitle),
            ],
          ),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Chip(
                backgroundColor:
                    palette.isDark ? palette.elevated : palette.surface,
                side: BorderSide(
                  color: palette.isDark
                      ? Colors.white.withValues(alpha: 0.18)
                      : palette.border,
                ),
                avatar: CircleAvatar(backgroundColor: statusColor, radius: 5),
                label: Text(
                  _connectionStatus == 'connected'
                      ? _strings.statusConnected
                      : (_connectionStatus == 'reconnecting'
                          ? 'Reconnecting'
                          : _strings.statusOffline),
                  style: TextStyle(
                      color: palette.textPrimary,
                      fontSize: 12,
                      fontWeight: FontWeight.w600),
                ),
              ),
            ),
            IconButton(
              icon: Icon(
                Icons.notifications_none_rounded,
                color: _notifications.isNotEmpty
                    ? palette.accent
                    : palette.textPrimary,
              ),
              tooltip: 'Notifications',
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => Scaffold(
                      appBar: AppBar(title: const Text('Notifications')),
                      body: _buildAlertsTab(palette),
                    ),
                  ),
                );
              },
            ),
            const SizedBox(width: 4),
          ],
        ),
        body: Column(
          children: [
            if (_screenMirrorActive) _buildMirrorPrivacyBanner(palette),
            Expanded(
              child: IndexedStack(
                index: _tabIndex,
                children: [
                  _buildHomeTab(palette),
                  _buildFilesTab(palette),
                  _buildDevicesTab(palette),
                  _buildSettingsTab(palette),
                ],
              ),
            ),
          ],
        ),
        bottomNavigationBar: BeruFloatingNavBar(
          currentIndex: _tabIndex,
          onTap: (i) => setState(() => _tabIndex = i),
          centerOrbListening: _orbState == BeruOrbState.listening,
          onCenterOrbTap: () => _openVoiceMode(startListening: true),
          items: const [
            BeruNavItem(label: 'Home', icon: Icons.home_outlined),
            BeruNavItem(label: 'Files', icon: Icons.folder_outlined),
            BeruNavItem(label: 'Devices', icon: Icons.devices_rounded),
            BeruNavItem(label: 'Settings', icon: Icons.settings_outlined),
          ],
        ),
      ),
    );
  }

  Widget _buildHomeTab(BeruPalette palette) {
    final bottomPad = BeruFloatingNavBar.totalBottomPadding(context);
    final pcDevice = _onlineDevices.firstWhere(
      (d) => d['platform'] == 'windows',
      orElse: () => <String, dynamic>{},
    );
    final pcName = (pcDevice['name'] ?? 'Windows PC').toString();
    final isListening = _orbState == BeruOrbState.listening;

    return Container(
      decoration: palette.isDark
          ? BoxDecoration(color: palette.canvas)
          : BoxDecoration(
              gradient: RadialGradient(
                center: const Alignment(0, -0.38),
                radius: 0.92,
                colors: [
                  palette.accent.withValues(alpha: 0.09),
                  palette.canvas,
                ],
              ),
            ),
      child: RefreshIndicator(
        color: palette.accent,
        backgroundColor: palette.surface,
        onRefresh: _refreshAll,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(18, 10, 18, bottomPad),
          children: [
            if (_connectionStatus == 'reconnecting') const BeruPullRefresh(),
            if (_activeCall != null) _buildIncomingCallBanner(palette),
            Text(
              'OneBridge continuity',
              style: TextStyle(
                fontSize: 11,
                color: palette.textSecondary,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              _homeGreeting(),
              style: Theme.of(context).textTheme.headlineMedium,
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color:
                        pcDevice.isNotEmpty ? palette.sage : palette.textMuted,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  'Phone',
                  style: TextStyle(fontSize: 12, color: palette.textSecondary),
                ),
                Container(
                  width: 24,
                  height: 1,
                  margin: const EdgeInsets.symmetric(horizontal: 8),
                  color: palette.border,
                ),
                Text(
                  pcDevice.isNotEmpty ? pcName : 'No PC online',
                  style: TextStyle(fontSize: 12, color: palette.textSecondary),
                ),
              ],
            ),
            const SizedBox(height: 16),
            GestureDetector(
              onTap: () => _openVoiceMode(startListening: true),
              onLongPress: () => _openVoiceMode(startListening: true),
              child: Card(
                color: palette.surface,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(
                    color: palette.isDark
                        ? Colors.white.withValues(alpha: 0.24)
                        : palette.border,
                    width: 1,
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 14, vertical: 12),
                  child: Row(
                    children: [
                      BeruOrb(
                        state: _orbState,
                        size: 72,
                        liveText: _liveTranscript,
                        responseText: _assistantReply,
                        onTap: () => _openVoiceMode(startListening: true),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  width: 6,
                                  height: 6,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: palette.accent,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  isListening
                                      ? 'Voice active'
                                      : 'OneBridge Voice',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: palette.accent,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              isListening ? "I'm listening..." : 'Tap to talk',
                              style: Theme.of(context)
                                  .textTheme
                                  .titleMedium
                                  ?.copyWith(fontWeight: FontWeight.w700),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Say "Hey OneBridge" or open full Voice Mode',
                              style: TextStyle(
                                color: palette.textSecondary,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        Icons.open_in_full_rounded,
                        size: 18,
                        color: palette.textSecondary,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (_liveTranscript.isNotEmpty || _assistantReply.isNotEmpty) ...[
              const SizedBox(height: 14),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (_liveTranscript.isNotEmpty)
                        Text('"$_liveTranscript"',
                            style: TextStyle(color: palette.textSecondary)),
                      if (_assistantReply.isNotEmpty) ...[
                        if (_liveTranscript.isNotEmpty)
                          const SizedBox(height: 6),
                        Text(_assistantReply,
                            style: TextStyle(
                                color: palette.textPrimary,
                                fontWeight: FontWeight.w600)),
                      ],
                    ],
                  ),
                ),
              ),
            ],
            if (_pendingConfirm != null) ...[
              const SizedBox(height: 12),
              ConfirmationCard(
                item: _pendingConfirm!,
                onConfirm: _confirmPending,
                onCancel: _cancelPending,
              ),
            ],
            const SizedBox(height: 16),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _quickChip(palette, 'Set volume to 50'),
                  const SizedBox(width: 8),
                  _quickChip(palette, 'Read my notifications'),
                  const SizedBox(width: 8),
                  _quickChip(palette, 'Lock PC'),
                  const SizedBox(width: 8),
                  ActionChip(
                    backgroundColor:
                        palette.isDark ? palette.elevated : palette.surface,
                    side: BorderSide(
                      color: palette.isDark
                          ? Colors.white.withValues(alpha: 0.16)
                          : palette.border,
                    ),
                    label: Text('Sync Clipboard',
                        style: TextStyle(
                            color: palette.textPrimary, fontSize: 12)),
                    onPressed: _pushLocalClipboard,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _commandController,
                    onSubmitted: (_) => _submitTextCommand(),
                    decoration: InputDecoration(
                      hintText: _strings.cmdPlaceholder,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  style: IconButton.styleFrom(
                    backgroundColor:
                        palette.isDark ? palette.accent : palette.saddle,
                    foregroundColor:
                        palette.isDark ? palette.onAccent : Colors.white,
                    minimumSize: const Size(48, 48),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: _submitTextCommand,
                  icon: const Icon(Icons.send_rounded),
                ),
              ],
            ),
            const SizedBox(height: 18),
            if (_recentActivity.isEmpty)
              Card(
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: palette.sage.withValues(alpha: 0.16),
                    child: Icon(Icons.check_rounded,
                        color: palette.sage, size: 18),
                  ),
                  title: const Text('Ready across devices',
                      style:
                          TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                  subtitle: Text('Tap the orb or ask anything to begin.',
                      style: TextStyle(
                          color: palette.textSecondary, fontSize: 12)),
                ),
              ),
            ..._recentActivity.take(4).map(
                  (a) => Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    child: ListTile(
                      dense: true,
                      leading: CircleAvatar(
                        radius: 16,
                        backgroundColor: palette.sage.withValues(alpha: 0.16),
                        child: Icon(Icons.check_rounded,
                            color: palette.sage, size: 16),
                      ),
                      title: Text(a['title'] ?? '',
                          style: const TextStyle(
                              fontWeight: FontWeight.w600, fontSize: 13)),
                      subtitle: Text(a['detail'] ?? '',
                          style: TextStyle(
                              color: palette.textSecondary, fontSize: 12)),
                    ),
                  ),
                ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('Continue across devices',
                    style: Theme.of(context).textTheme.titleMedium),
                TextButton(
                  onPressed: () => setState(() => _tabIndex = 1),
                  child: Text('Files', style: TextStyle(color: palette.accent)),
                ),
              ],
            ),
            Card(
              child: ListTile(
                leading: Container(
                  width: 40,
                  height: 44,
                  decoration: BoxDecoration(
                    color: palette.elevated,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child:
                      Icon(Icons.send_to_mobile_rounded, color: palette.accent),
                ),
                title: const Text('Send file or push clipboard',
                    style:
                        TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                subtitle: Text('Direct LAN handoff to Windows PC',
                    style:
                        TextStyle(color: palette.textSecondary, fontSize: 12)),
                trailing: const Icon(Icons.chevron_right),
                onTap: _pickAndUploadFileToPc,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _quickChip(BeruPalette palette, String text) {
    return ActionChip(
      backgroundColor: palette.isDark ? palette.elevated : palette.surface,
      side: BorderSide(
        color: palette.isDark
            ? Colors.white.withValues(alpha: 0.16)
            : palette.border,
      ),
      label: Text(text, style: TextStyle(color: palette.textPrimary)),
      onPressed: () {
        _commandController.text = text;
        _submitTextCommand();
      },
    );
  }

  Widget _buildFilesTab(BeruPalette palette) {
    final bottomPad = BeruFloatingNavBar.totalBottomPadding(context);
    final isOffline = _connectionStatus != 'connected';
    return LayoutBuilder(
      builder: (context, constraints) {
        final offlineMinHeight =
            (constraints.maxHeight - (_recentTransfers.isEmpty ? 210 : 250))
                .clamp(260.0, 480.0);
        return RefreshIndicator(
          color: palette.accent,
          backgroundColor: palette.surface,
          onRefresh: _refreshAll,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(18, 12, 18, bottomPad),
            children: [
              Text('Local transfer',
                  style: TextStyle(fontSize: 11, color: palette.textSecondary)),
              const SizedBox(height: 2),
              Text('Shared files',
                  style: Theme.of(context).textTheme.headlineMedium),
              const SizedBox(height: 16),
              if (isOffline) ...[
                Container(
                  key: const ValueKey('files_offline_state'),
                  constraints: BoxConstraints(minHeight: offlineMinHeight),
                  alignment: Alignment.center,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 20, vertical: 32),
                  decoration: BoxDecoration(
                    color: palette.isDark ? palette.surface : palette.surface,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: palette.isDark
                          ? Colors.white.withValues(alpha: 0.14)
                          : palette.border,
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 68,
                        height: 68,
                        decoration: BoxDecoration(
                          color: palette.elevated,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: palette.isDark
                                ? Colors.white.withValues(alpha: 0.18)
                                : palette.border,
                          ),
                        ),
                        child: Icon(
                          Icons.wifi_off_rounded,
                          size: 32,
                          color: palette.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 18),
                      Text(
                        'You are offline',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                              color: palette.textPrimary,
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'You can’t send files while disconnected.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13,
                          color: palette.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ] else ...[
                Row(
                  children: [
                    Expanded(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(15),
                        onTap: _pickAndUploadFileToPc,
                        child: Container(
                          height: 102,
                          decoration: BoxDecoration(
                            color: palette.isDark
                                ? palette.elevated
                                : palette.surface,
                            border: Border.all(
                              color: palette.isDark
                                  ? Colors.white.withValues(alpha: 0.16)
                                  : palette.border,
                            ),
                            borderRadius: BorderRadius.circular(15),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.send_rounded, color: palette.accent),
                              const SizedBox(height: 6),
                              const Text('Send files',
                                  style: TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 13)),
                              Text('From this phone',
                                  style: TextStyle(
                                      fontSize: 11,
                                      color: palette.textSecondary)),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(15),
                        onTap: () {
                          _commandController.text = 'Find files on PC';
                          _submitTextCommand();
                          setState(() => _tabIndex = 0);
                        },
                        child: Container(
                          height: 102,
                          decoration: BoxDecoration(
                            color: palette.isDark
                                ? palette.elevated
                                : palette.surface,
                            border: Border.all(
                              color: palette.isDark
                                  ? Colors.white.withValues(alpha: 0.16)
                                  : palette.border,
                            ),
                            borderRadius: BorderRadius.circular(15),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.folder_open_rounded,
                                  color: palette.accent),
                              const SizedBox(height: 6),
                              const Text('Browse PC',
                                  style: TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 13)),
                              Text('Ask Windows PC',
                                  style: TextStyle(
                                      fontSize: 11,
                                      color: palette.textSecondary)),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 22),
              Text('Recent transfers',
                  style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              if (_recentTransfers.isEmpty)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      isOffline
                          ? 'No local transfers yet • Past shared files appear here.'
                          : 'No local transfers yet • Tap Send files to share directly over LAN.',
                      style:
                          TextStyle(color: palette.textSecondary, fontSize: 13),
                    ),
                  ),
                ),
          ..._recentTransfers.map((t) {
            final isReceived = _isReceivedTransfer(t);
            final keyId = (t['id'] ?? t['name'] ?? 'item').toString();
            return Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                onTap: isReceived ? () => _openRecentTransfer(t) : null,
                leading: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: palette.elevated,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(Icons.insert_drive_file_outlined,
                      color: palette.accent),
                ),
                title: Text(t['name'] ?? '',
                    style: const TextStyle(
                        fontWeight: FontWeight.w600, fontSize: 13)),
                subtitle: Text(t['detail'] ?? '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style:
                        TextStyle(fontSize: 11, color: palette.textSecondary)),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      (t['status'] ?? '').toUpperCase(),
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: t['status'] == 'Failed'
                            ? palette.terracotta
                            : palette.sage,
                      ),
                    ),
                    if (isReceived) ...[
                      const SizedBox(width: 4),
                      IconButton(
                        key: ValueKey('open_location_$keyId'),
                        onPressed: () => _openTransferLocation(t),
                        icon: Icon(
                          Icons.folder_open_rounded,
                          size: 18,
                          color: palette.textSecondary,
                        ),
                        tooltip: 'Open file location',
                        visualDensity: VisualDensity.compact,
                      ),
                    ],
                  ],
                ),
              ),
            );
          }),
            ],
          ),
        );
      },
    );
  }

  Widget _buildDevicesTab(BeruPalette palette) {
    final bottomPad = BeruFloatingNavBar.totalBottomPadding(context);
    final pcDevice = _onlineDevices.firstWhere(
      (d) => d['platform'] == 'windows',
      orElse: () => <String, dynamic>{},
    );
    final pcOnline = pcDevice.isNotEmpty;
    final pcTitle =
        pcOnline ? (pcDevice['name'] ?? 'Windows PC').toString() : 'Windows PC';

    return RefreshIndicator(
      color: palette.accent,
      backgroundColor: palette.surface,
      onRefresh: _refreshAll,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(18, 12, 18, bottomPad),
        children: [
          Text('Local network',
              style: TextStyle(fontSize: 11, color: palette.textSecondary)),
          const SizedBox(height: 2),
          Text('Your devices',
              style: Theme.of(context).textTheme.headlineMedium),
          const SizedBox(height: 20),
          Center(
            child: Column(
              children: [
                SizedBox(
                  width: 150,
                  height: 102,
                  child: Stack(
                    clipBehavior: Clip.none,
                    alignment: Alignment.center,
                    children: [
                      Container(
                        width: 130,
                        height: 88,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                              color: palette.textSecondary, width: 2),
                          color: palette.surface,
                        ),
                        child: Icon(Icons.desktop_windows_outlined,
                            size: 40, color: palette.textPrimary),
                      ),
                      Positioned(
                        right: 0,
                        bottom: 0,
                        child: Container(
                          width: 40,
                          height: 60,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(9),
                            border: Border.all(
                                color: palette.textSecondary, width: 2),
                            color: palette.isDark
                                ? palette.elevated
                                : palette.canvas,
                          ),
                          child: Icon(Icons.phone_outlined,
                              size: 20, color: palette.accent),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Text(pcTitle, style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 4),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: pcOnline ? palette.sage : palette.textMuted,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      pcOnline ? 'Connected now · Local' : 'Not connected yet',
                      style:
                          TextStyle(fontSize: 12, color: palette.textSecondary),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          Card(
            child: ListTile(
              title: Text('CONNECTION',
                  style: TextStyle(fontSize: 10, color: palette.textSecondary)),
              subtitle: const Text('Private and encrypted',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
              trailing: Icon(Icons.verified_user_outlined, color: palette.sage),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: _pairViaQrScanner,
              icon: const Icon(Icons.qr_code_scanner, size: 18),
              label: const Text('Pair a new device'),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Opens camera to scan the QR shown on OneBridge Desktop',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 11, color: palette.textSecondary),
          ),
          const SizedBox(height: 22),
          Text('Device controls',
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          _deviceControlRow(
            palette: palette,
            icon: Icons.notifications_none_rounded,
            label: 'Share notifications',
            value: _shareNotifications,
            onChanged: (v) {
              setState(() => _shareNotifications = v);
              _showSnack(v
                  ? 'Notification mirroring enabled'
                  : 'Notification mirroring paused');
            },
          ),
          const Divider(height: 1),
          _deviceControlRow(
            palette: palette,
            icon: Icons.insert_drive_file_outlined,
            label: 'File access',
            value: _fileAccessEnabled,
            onChanged: (v) {
              setState(() => _fileAccessEnabled = v);
              _showSnack(v
                  ? 'Remote file access enabled'
                  : 'Remote file access paused');
            },
          ),
          const Divider(height: 1),
          _deviceControlRow(
            palette: palette,
            icon: Icons.desktop_windows_outlined,
            label: 'Screen mirroring',
            value: _screenMirrorActive,
            onChanged: (v) {
              if (!v) {
                _stopScreenMirror(reason: 'user_stopped');
                return;
              }
              if (!pcOnline) {
                _showSnack('Connect Windows PC to share your screen.');
                return;
              }
              _promptMirrorConsent(
                sessionId: '',
                peerName: pcTitle,
                remoteViewerInitiated: false,
                viewerDeviceId: pcDevice['id']?.toString(),
              );
            },
          ),
          const SizedBox(height: 20),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Online Devices (${_onlineDevices.length})',
                  style: Theme.of(context).textTheme.titleMedium),
              if (_commandStatus.isNotEmpty) Chip(label: Text(_commandStatus)),
            ],
          ),
          const SizedBox(height: 8),
          if (_onlineDevices.isEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  'No paired devices online • Tap Pair a new device to scan Desktop QR',
                  style: TextStyle(color: palette.textSecondary),
                ),
              ),
            ),
          ..._onlineDevices.map((dev) {
            final isSelf = dev['id'] == _deviceId;
            final isWin = dev['platform'] == 'windows';
            return Card(
              margin: const EdgeInsets.only(bottom: 10),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(isWin ? Icons.laptop_windows : Icons.phone_android,
                            color: palette.accent),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${dev['name']}${isSelf ? ' (This Phone)' : ''}',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700),
                              ),
                              Text(
                                  '${dev['platform']} • ${dev['id'].toString().length > 8 ? dev['id'].toString().substring(0, 8) : dev['id']}',
                                  style: TextStyle(
                                      color: palette.textSecondary,
                                      fontSize: 12)),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (!isSelf) ...[
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        children: [
                          OutlinedButton(
                            onPressed: () => _sendCommandToDevice(
                                dev['id'].toString(), 'lock'),
                            child: const Text('Lock'),
                          ),
                          OutlinedButton(
                            onPressed: () => _sendCommandToDevice(
                                dev['id'].toString(), 'ping'),
                            child: const Text('Ping'),
                          ),
                          OutlinedButton(
                            onPressed: () => _revokeDevice(
                                dev['id'].toString(), dev['name'].toString()),
                            child: Text('Revoke',
                                style: TextStyle(color: palette.terracotta)),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _deviceControlRow({
    required BeruPalette palette,
    required IconData icon,
    required String label,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color:
                  palette.isDark ? palette.elevated : const Color(0xFFEEE5DC),
              borderRadius: BorderRadius.circular(9),
              border: palette.isDark
                  ? Border.all(color: Colors.white.withValues(alpha: 0.14))
                  : null,
            ),
            child: Icon(
              icon,
              size: 18,
              color: palette.isDark ? palette.textPrimary : const Color(0xFF8C5839),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              label,
              style: const TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 13,
              ),
            ),
          ),
          Switch(
            value: value,
            activeTrackColor: palette.accent,
            activeThumbColor:
                palette.isDark ? palette.onAccent : Colors.white,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }

  Widget _buildIncomingCallBanner(BeruPalette palette) {
    final caller =
        (_activeCall?['caller_display'] ?? 'Unknown Caller').toString();
    final state = (_activeCall?['state'] ?? 'ringing').toString();
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: palette.amber, width: 1.5),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.phone_in_talk, color: palette.amber),
                const SizedBox(width: 8),
                Text(
                  '${_strings.callIncoming} • ${state.toUpperCase()}',
                  style: TextStyle(
                      color: palette.amber, fontWeight: FontWeight.w800),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(caller, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => _actOnCall('reject'),
                    child: Text(_strings.actionDecline),
                  ),
                ),
                if (state == 'ringing') ...[
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: () => _actOnCall('answer'),
                      child: Text(_strings.actionAnswer),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAlertsTab(BeruPalette palette) {
    final bottomPad = BeruFloatingNavBar.totalBottomPadding(context);
    final filtered = _notifFilter == 'replyable'
        ? _notifications.where((n) => n['can_reply'] == true).toList()
        : _notifications;

    return RefreshIndicator(
      color: palette.accent,
      backgroundColor: palette.surface,
      onRefresh: _refreshAll,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(18, 12, 18, bottomPad),
        children: [
          if (_activeCall != null) _buildIncomingCallBanner(palette),
          Text('OneBridge bridge',
              style: TextStyle(fontSize: 11, color: palette.textSecondary)),
          const SizedBox(height: 2),
          Text('Notifications',
              style: Theme.of(context).textTheme.headlineMedium),
          const SizedBox(height: 12),
          Row(
            children: [
              ChoiceChip(
                label: Text('All (${_notifications.length})'),
                selected: _notifFilter == 'all',
                onSelected: (_) => setState(() => _notifFilter = 'all'),
              ),
              const SizedBox(width: 8),
              ChoiceChip(
                label: const Text('Replyable'),
                selected: _notifFilter == 'replyable',
                onSelected: (_) => setState(() => _notifFilter = 'replyable'),
              ),
              const Spacer(),
              IconButton(
                icon: Icon(Icons.tune, color: palette.accent),
                tooltip: 'Notification Allowlist',
                onPressed: _showAllowlistSheet,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Card(
            child: ListTile(
              leading: Icon(Icons.shield_outlined, color: palette.sage),
              title: Text(
                'Mirroring (${_allowlistPackages.length} apps allowed)',
                style:
                    const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
              ),
              subtitle: Text(
                'SMS Quota: ${_smsQuota?['hour_remaining'] ?? 5} / ${_smsQuota?['hour_limit'] ?? 5} remaining this hour',
                style: TextStyle(color: palette.textSecondary, fontSize: 12),
              ),
            ),
          ),
          const SizedBox(height: 12),
          if (filtered.isEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Text(
                  'No alerts yet • Allowed phone notifications and calls appear here',
                  style: TextStyle(color: palette.textSecondary),
                ),
              ),
            ),
          ...filtered.map((n) {
            final id = n['id'].toString();
            final appLabel =
                (n['app_name'] ?? n['package_name'] ?? 'A').toString();
            final initial =
                appLabel.isNotEmpty ? appLabel[0].toUpperCase() : 'N';
            final ctrl = _replyControllers.putIfAbsent(
                id, () => TextEditingController());
            final canReply = n['can_reply'] == true;
            return Card(
              margin: const EdgeInsets.only(bottom: 10),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: palette.isDark
                                ? palette.elevated
                                : const Color(0xFF805B48),
                            borderRadius: BorderRadius.circular(9),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            initial,
                            style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                appLabel,
                                style: TextStyle(
                                    fontSize: 11, color: palette.textSecondary),
                              ),
                              Text(
                                (n['title'] ?? 'Notification').toString(),
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700, fontSize: 14),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close, size: 18),
                          onPressed: () => _actOnNotification(id, 'dismiss'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text((n['body'] ?? '').toString(),
                        style: TextStyle(
                            color: palette.textPrimary, fontSize: 13)),
                    if (canReply) ...[
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: ctrl,
                              decoration: InputDecoration(
                                isDense: true,
                                hintText: _strings.notifReplyPlaceholder,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          ElevatedButton(
                            onPressed: () {
                              final txt = ctrl.text.trim();
                              if (txt.isEmpty) return;
                              ctrl.clear();
                              _actOnNotification(id, 'reply', replyText: txt);
                            },
                            child: const Text('Reply'),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            );
          }),
        ],
      ),
    );
  }

  Future<void> _showAllowlistSheet() async {
    const commonApps = {
      'com.whatsapp': 'WhatsApp',
      'com.google.android.apps.messaging': 'Google Messages',
      'org.telegram.messenger': 'Telegram',
      'org.thoughtcrime.securesms': 'Signal',
      'com.Slack': 'Slack',
    };
    final selected = Set<String>.from(_allowlistPackages);
    await showModalBottomSheet(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Notification Allowlist (Default-Deny)',
                  style: Theme.of(ctx).textTheme.titleMedium),
              const SizedBox(height: 8),
              ...commonApps.entries.map(
                (e) => CheckboxListTile(
                  title: Text(e.value),
                  subtitle: Text(e.key),
                  value: selected.contains(e.key),
                  onChanged: (v) {
                    setSheetState(() {
                      if (v == true) {
                        selected.add(e.key);
                      } else {
                        selected.remove(e.key);
                      }
                    });
                  },
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () async {
                    await http.put(
                      Uri.parse('$_hubUrl/notifications/allowlist'),
                      headers: {
                        'Authorization': 'Bearer $_deviceToken',
                        'Content-Type': 'application/json'
                      },
                      body: jsonEncode({'packages': selected.toList()}),
                    );
                    setState(() => _allowlistPackages = selected.toList());
                    if (ctx.mounted) Navigator.pop(ctx);
                  },
                  child: const Text('Save Allowlist'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _settingsLeadingIcon(BeruPalette palette, IconData icon) {
    return Container(
      width: 34,
      height: 34,
      decoration: BoxDecoration(
        color: palette.elevated,
        borderRadius: BorderRadius.circular(10),
        border: palette.isDark
            ? Border.all(color: Colors.white.withValues(alpha: 0.14))
            : null,
      ),
      child: Icon(icon, size: 18, color: palette.accent),
    );
  }

  void _showHubAndDiagnosticsSheet(BeruPalette palette) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: palette.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(
            20, 20, 20, MediaQuery.of(ctx).viewInsets.bottom + 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Hub & Diagnostics',
                style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 6),
            Text(
              'OneBridge v1.0 · Device ID: ${_deviceId.isEmpty ? "unregistered" : _deviceId.substring(0, _deviceId.length > 8 ? 8 : _deviceId.length)}',
              style: TextStyle(color: palette.textSecondary, fontSize: 12),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _hubUrlController,
                    decoration: const InputDecoration(labelText: 'Hub URL'),
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                  onPressed: () {
                    _saveHubUrl(_hubUrlController.text);
                    Navigator.pop(ctx);
                  },
                  child: const Text('Save'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading:
                  Icon(Icons.battery_saver_outlined, color: palette.accent),
              title: const Text('Battery Optimization Exemption'),
              subtitle:
                  const Text('Keep OneBridge connected reliably in background'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {
                Navigator.pop(ctx);
                _nativeBridge.openBatteryOptimizationSettings();
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSettingsTab(BeruPalette palette) {
    final bottomPad = BeruFloatingNavBar.totalBottomPadding(context);
    return RefreshIndicator(
      color: palette.accent,
      backgroundColor: palette.surface,
      onRefresh: _refreshAll,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(18, 12, 18, bottomPad),
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('OneBridge',
                      style: TextStyle(
                          fontSize: 12,
                          color: palette.textSecondary,
                          fontWeight: FontWeight.w500)),
                  Text('Settings',
                      style: Theme.of(context).textTheme.headlineMedium),
                ],
              ),
              IconButton.outlined(
                style: palette.isDark
                    ? IconButton.styleFrom(
                        backgroundColor: palette.elevated,
                        side: BorderSide(
                          color: Colors.white.withValues(alpha: 0.18),
                        ),
                      )
                    : null,
                onPressed: () => _showHubAndDiagnosticsSheet(palette),
                icon: const Icon(Icons.more_horiz_rounded),
                tooltip: 'Hub & Diagnostics',
              ),
            ],
          ),
          const SizedBox(height: 16),
          Card(
            child: ListTile(
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              leading: CircleAvatar(
                radius: 22,
                backgroundColor: palette.isDark
                    ? palette.elevated
                    : const Color(0xFF855D49),
                child: Text(_profileInitials(),
                    style: TextStyle(
                        color: palette.isDark ? palette.accent : Colors.white,
                        fontWeight: FontWeight.w700,
                        fontSize: 13)),
              ),
              title: Text(
                  _profileName.trim().isNotEmpty
                      ? _profileName.trim()
                      : 'Local profile',
                  style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text(
                  _profileName.trim().isNotEmpty
                      ? 'Local display name · Tap to edit'
                      : 'Tap to set your name · Local hub',
                  style: TextStyle(color: palette.textSecondary, fontSize: 12)),
              trailing: Icon(Icons.edit_outlined,
                  size: 18, color: palette.textSecondary),
              onTap: () => _showEditProfileNameDialog(palette),
            ),
          ),
          const SizedBox(height: 20),
          Text('PRIVACY & CONTROL',
              style: TextStyle(
                  fontSize: 10,
                  letterSpacing: 1.0,
                  color: palette.textSecondary,
                  fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: _settingsLeadingIcon(
                      palette, Icons.verified_user_outlined),
                  title: const Text('Permissions',
                      style: TextStyle(fontWeight: FontWeight.w600)),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _permStatus.isEmpty
                            ? 'Review'
                            : '${_permStatus.values.where((v) => v).length} of 7 allowed',
                        style: TextStyle(
                            color: palette.textSecondary, fontSize: 12),
                      ),
                      const SizedBox(width: 4),
                      Icon(Icons.chevron_right, color: palette.textSecondary),
                    ],
                  ),
                  onTap: () async {
                    await Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) =>
                            AppPermissionsScreen(nativeBridge: _nativeBridge),
                      ),
                    );
                    await _refreshPermissions();
                  },
                ),
                const Divider(height: 1),
                ListTile(
                  leading:
                      _settingsLeadingIcon(palette, Icons.mic_none_rounded),
                  title: const Text('Voice & microphone',
                      style: TextStyle(fontWeight: FontWeight.w600)),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('On-device',
                          style: TextStyle(
                              color: palette.textSecondary, fontSize: 12)),
                      const SizedBox(width: 4),
                      Icon(Icons.chevron_right, color: palette.textSecondary),
                    ],
                  ),
                  onTap: () async {
                    final ok =
                        await _nativeBridge.requestMicrophonePermission();
                    _showSnack(ok
                        ? 'Microphone permission active for voice commands'
                        : 'Microphone access denied — allow in Android settings');
                  },
                ),
                const Divider(height: 1),
                ListTile(
                  leading:
                      _settingsLeadingIcon(palette, Icons.translate_rounded),
                  title: const Text('Speech recognition language',
                      style: TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text(
                    'Applies to English, Hindi/Hinglish & Telugu/Tenglish',
                    style:
                        TextStyle(color: palette.textSecondary, fontSize: 12),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_speechLanguageLabel(_speechLanguage),
                          style: TextStyle(
                              color: palette.textSecondary, fontSize: 12)),
                      const SizedBox(width: 4),
                      Icon(Icons.chevron_right, color: palette.textSecondary),
                    ],
                  ),
                  onTap: () => _showSpeechLanguageSheet(palette),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: _settingsLeadingIcon(
                      palette, Icons.notifications_none_rounded),
                  title: const Text('Notification access',
                      style: TextStyle(fontWeight: FontWeight.w600)),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('System',
                          style: TextStyle(
                              color: palette.textSecondary, fontSize: 12)),
                      const SizedBox(width: 4),
                      Icon(Icons.chevron_right, color: palette.textSecondary),
                    ],
                  ),
                  onTap: _nativeBridge.openNotificationListenerSettings,
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          Text('PERSONALIZE',
              style: TextStyle(
                  fontSize: 10,
                  letterSpacing: 1.0,
                  color: palette.textSecondary,
                  fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: _settingsLeadingIcon(
                      palette, Icons.auto_awesome_outlined),
                  title: const Text('Routines & memory',
                      style: TextStyle(fontWeight: FontWeight.w600)),
                  trailing:
                      Icon(Icons.chevron_right, color: palette.textSecondary),
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => PersonalizationScreen(
                          hubBaseUrl: _hubUrl,
                          deviceToken: _deviceToken,
                          strings: _strings,
                        ),
                      ),
                    );
                  },
                ),
                const Divider(height: 1),
                ListTile(
                  leading:
                      _settingsLeadingIcon(palette, Icons.wb_sunny_outlined),
                  title: const Text('Appearance',
                      style: TextStyle(fontWeight: FontWeight.w600)),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(widget.isDarkMode ? 'Dark' : 'Light',
                          style: TextStyle(
                              color: palette.textSecondary, fontSize: 12)),
                      const SizedBox(width: 8),
                      Switch(
                        value: widget.isDarkMode,
                        onChanged: widget.onToggleTheme,
                      ),
                    ],
                  ),
                  onTap: () => widget.onToggleTheme?.call(!widget.isDarkMode),
                ),
                const Divider(height: 1),
                ListTile(
                  leading:
                      _settingsLeadingIcon(palette, Icons.translate_rounded),
                  title: const Text('Language / भाषा',
                      style: TextStyle(fontWeight: FontWeight.w600)),
                  trailing: DropdownButton<String>(
                    value: widget.localeCode,
                    underline: const SizedBox.shrink(),
                    items: const [
                      DropdownMenuItem(value: 'en', child: Text('English')),
                      DropdownMenuItem(value: 'hi', child: Text('हिन्दी')),
                    ],
                    onChanged: (v) {
                      if (v != null) widget.onChangeLocale?.call(v);
                    },
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          Text('ONEBRIDGE',
              style: TextStyle(
                  fontSize: 10,
                  letterSpacing: 1.0,
                  color: palette.textSecondary,
                  fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading:
                      _settingsLeadingIcon(palette, Icons.settings_outlined),
                  title: const Text('About & diagnostics',
                      style: TextStyle(fontWeight: FontWeight.w600)),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('v1.0',
                          style: TextStyle(
                              color: palette.textSecondary, fontSize: 12)),
                      const SizedBox(width: 4),
                      Icon(Icons.chevron_right, color: palette.textSecondary),
                    ],
                  ),
                  onTap: () => _showHubAndDiagnosticsSheet(palette),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: _settingsLeadingIcon(palette, Icons.logout),
                  title: Text('Reset Registration',
                      style: TextStyle(
                          color: palette.terracotta,
                          fontWeight: FontWeight.w600)),
                  subtitle: Text(
                      'Unpair this phone and clear local credentials',
                      style: TextStyle(
                          color: palette.textSecondary, fontSize: 12)),
                  onTap: () async {
                    _disconnectWebSocket();
                    await _storage.delete(key: 'device_token');
                    await _storage.delete(key: 'device_id');
                    setState(() {
                      _deviceToken = '';
                      _deviceId = '';
                      _onlineDevices = [];
                    });
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class QrScannerScreen extends StatelessWidget {
  const QrScannerScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const PairingScannerScreen();
  }
}

class _EditProfileNameDialog extends StatefulWidget {
  final String initialName;
  final BeruPalette palette;

  const _EditProfileNameDialog({
    required this.initialName,
    required this.palette,
  });

  @override
  State<_EditProfileNameDialog> createState() => _EditProfileNameDialogState();
}

class _EditProfileNameDialogState extends State<_EditProfileNameDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialName);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = widget.palette;
    return AlertDialog(
      backgroundColor: palette.surface,
      title: const Text('Local profile'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Set the display name used for your Home greeting.',
            style: TextStyle(fontSize: 12, color: palette.textSecondary),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('profile_name_input'),
            controller: _controller,
            autofocus: true,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'Display name',
              hintText: 'e.g. Sanjay',
            ),
            onSubmitted: (val) => Navigator.pop(context, val),
          ),
        ],
      ),
      actions: [
        if (widget.initialName.trim().isNotEmpty)
          TextButton(
            onPressed: () => Navigator.pop(context, ''),
            child:
                Text('Clear', style: TextStyle(color: palette.textSecondary)),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: () => Navigator.pop(context, _controller.text),
          child: const Text('Save'),
        ),
      ],
    );
  }
}
