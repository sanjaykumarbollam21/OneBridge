import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import 'package:http/http.dart' as http;
import 'package:onebridge_mobile/l10n/onebridge_localizations.dart';
import 'package:onebridge_mobile/services/native_bridge.dart';
import 'package:onebridge_mobile/theme/onebridge_theme.dart';
import 'package:onebridge_mobile/widgets/onebridge_loaders.dart';

/// Multi-step onboarding wizard per UX_SPEC.md Section 2 & 12:
/// Step 0: Privacy Commitments Welcome
/// Step 1: Hub URL + 3s /health check + HubUnreachableCard diagnostics
/// Step 2: Register First Device / Scan QR / Enter 6-char code
/// Step 3: Permission Rationale + OEM Battery Optimization guide
class OnboardingScreen extends StatefulWidget {
  final String initialHubUrl;
  final BeruStrings strings;
  final BeruNativeBridgeService nativeBridge;
  final Future<void> Function(String hubUrl) onSaveHubUrl;
  final Future<bool> Function(String hubUrl) onRegisterFirst;
  final Future<bool> Function(String hubUrl, String code) onPairWithCode;
  final Future<String?> Function() onScanQr;
  final VoidCallback onComplete;

  const OnboardingScreen({
    super.key,
    required this.initialHubUrl,
    required this.strings,
    required this.nativeBridge,
    required this.onSaveHubUrl,
    required this.onRegisterFirst,
    required this.onPairWithCode,
    required this.onScanQr,
    required this.onComplete,
  });

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  int _step = 0;
  bool _checkingHealth = false;
  bool _hubReachable = false;
  String? _healthError;
  bool _busy = false;
  Map<String, bool> _permStatus = {};

  late final TextEditingController _hubController;
  final TextEditingController _codeController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _hubController = TextEditingController(
      text: widget.initialHubUrl.isNotEmpty
          ? widget.initialHubUrl
          : 'http://192.168.1.10:8000',
    );
    _refreshPermissions();
  }

  @override
  void dispose() {
    _hubController.dispose();
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _refreshPermissions() async {
    final map = await widget.nativeBridge.checkPermissionStatus();
    if (mounted) setState(() => _permStatus = map);
  }

  Future<void> _testHubConnection() async {
    final url = _hubController.text.trim().replaceAll(RegExp(r'/+$'), '');
    if (url.isEmpty) return;

    setState(() {
      _checkingHealth = true;
      _healthError = null;
      _hubReachable = false;
    });

    try {
      final res = await http
          .get(Uri.parse('$url/health'))
          .timeout(const Duration(seconds: 3));
      if (res.statusCode == 200) {
        await widget.onSaveHubUrl(url);
        if (mounted) {
          setState(() {
            _hubReachable = true;
            _checkingHealth = false;
          });
        }
      } else {
        setState(() {
          _healthError = 'Hub responded with HTTP ${res.statusCode}';
          _checkingHealth = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _healthError = widget.strings.hubUnreachableDesc(url);
          _checkingHealth = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = BeruPalette.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.strings.appTitle),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: Center(
              child: Text(
                'Step ${_step + 1} of 4',
                style: TextStyle(
                    color: palette.textSecondary, fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            LinearProgressIndicator(
              value: (_step + 1) / 4,
              backgroundColor: palette.elevated,
              valueColor: AlwaysStoppedAnimation(palette.accent),
              borderRadius: BorderRadius.circular(9999),
            ),
            const SizedBox(height: 24),
            if (_step == 0) _buildWelcomeStep(palette),
            if (_step == 1) _buildHubStep(palette),
            if (_step == 2) _buildPairStep(palette),
            if (_step == 3) _buildPermissionStep(palette),
          ],
        ),
      ),
    );
  }

  Widget _buildWelcomeStep(BeruPalette palette) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Your Private Cross-Device Assistant',
          style: Theme.of(context).textTheme.headlineMedium,
        ),
        const SizedBox(height: 12),
        Text(
          'OneBridge runs on your local network, connecting your Android phone and Windows PC without cloud surveillance.',
          style: TextStyle(color: palette.textSecondary, height: 1.45),
        ),
        const SizedBox(height: 20),
        _privacyTile(palette, Icons.mic_off_outlined, 'Push-to-Talk Only',
            'Your microphone is never active in the background. Audio streams only when you tap.'),
        _privacyTile(palette, Icons.shield_outlined, 'Banking & OTPs Excluded',
            'Banking, authenticator apps, and one-time passcodes are never mirrored to other devices.'),
        _privacyTile(
            palette,
            Icons.lock_outline,
            'Masked Numbers & Explicit Confirm',
            'Outgoing SMS and calls always mask phone numbers and ask your confirmation.'),
        const SizedBox(height: 24),
        SizedBox(
          width: double.infinity,
          child: ElevatedButton(
            onPressed: () => setState(() => _step = 1),
            child: const Text('Get Started'),
          ),
        ),
      ],
    );
  }

  Widget _privacyTile(
      BeruPalette palette, IconData icon, String title, String subtitle) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: palette.elevated,
          child: Icon(icon, color: palette.accent),
        ),
        title: Text(title,
            style: TextStyle(
                fontWeight: FontWeight.w700, color: palette.textPrimary)),
        subtitle:
            Text(subtitle, style: TextStyle(color: palette.textSecondary)),
      ),
    );
  }

  Widget _buildHubStep(BeruPalette palette) {
    final url = _hubController.text.trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Connect to OneBridge Hub',
            style: Theme.of(context).textTheme.headlineMedium),
        const SizedBox(height: 8),
        Text(
          'Enter the LAN URL shown by your PC Hub (e.g. http://192.168.1.10:8000).',
          style: TextStyle(color: palette.textSecondary),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _hubController,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(
            labelText: 'Hub Base URL',
            hintText: 'http://192.168.1.10:8000',
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: ElevatedButton.icon(
                onPressed: _checkingHealth ? null : _testHubConnection,
                icon: _checkingHealth
                    ? const BeruEmberSpinner(size: 18)
                    : const Icon(Icons.wifi_find),
                label:
                    Text(_checkingHealth ? 'Checking...' : 'Test Connection'),
              ),
            ),
            const SizedBox(width: 10),
            OutlinedButton.icon(
              onPressed: () async {
                final scanned = await widget.onScanQr();
                if (scanned == null || scanned.isEmpty) return;
                try {
                  final parsed = jsonDecode(scanned);
                  if (parsed is Map && parsed['hub_url'] != null) {
                    _hubController.text = parsed['hub_url'].toString();
                    if (parsed['code'] != null) {
                      _codeController.text = parsed['code'].toString();
                    }
                    await _testHubConnection();
                  }
                } catch (_) {}
              },
              icon: const Icon(Icons.qr_code_scanner),
              label: const Text('Scan QR'),
            ),
          ],
        ),
        if (_hubReachable) ...[
          const SizedBox(height: 16),
          Card(
            child: ListTile(
              leading: Icon(Icons.check_circle, color: palette.sage),
              title: Text('Hub Connected',
                  style: TextStyle(
                      color: palette.sage, fontWeight: FontWeight.w700)),
              subtitle: Text('Verified $url/health',
                  style: TextStyle(color: palette.textSecondary)),
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: () => setState(() => _step = 2),
              child: const Text('Continue to Pairing'),
            ),
          ),
        ],
        if (_healthError != null) ...[
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.error_outline, color: palette.terracotta),
                      const SizedBox(width: 8),
                      Text(
                        widget.strings.hubUnreachableTitle,
                        style: TextStyle(
                            color: palette.terracotta,
                            fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(_healthError!,
                      style: TextStyle(color: palette.textPrimary)),
                  const SizedBox(height: 10),
                  Text(
                    '1. Verify OneBridge Hub is running on your PC.\n'
                    '2. Verify phone and PC share the same Wi-Fi (AP isolation off).\n'
                    '3. Check Windows Firewall allows inbound port 8000.',
                    style:
                        TextStyle(color: palette.textSecondary, fontSize: 13),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: _testHubConnection,
                    icon: const Icon(Icons.refresh),
                    label: Text(widget.strings.actionRetry),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildPairStep(BeruPalette palette) {
    final url = _hubController.text.trim().replaceAll(RegExp(r'/+$'), '');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Pair This Phone',
            style: Theme.of(context).textTheme.headlineMedium),
        const SizedBox(height: 8),
        Text(
          'Scan the QR code from OneBridge Desktop or enter the 6-character pairing code. If this is your very first device, register it directly.',
          style: TextStyle(color: palette.textSecondary),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _codeController,
          textCapitalization: TextCapitalization.characters,
          decoration: const InputDecoration(
            labelText: '6-Character Pairing Code',
            hintText: 'A1B2C3',
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: ElevatedButton(
                onPressed: _busy
                    ? null
                    : () async {
                        final code = _codeController.text.trim();
                        if (code.isEmpty) return;
                        setState(() => _busy = true);
                        final ok = await widget.onPairWithCode(url, code);
                        if (mounted) {
                          setState(() => _busy = false);
                          if (ok) setState(() => _step = 3);
                        }
                      },
                child: _busy
                    ? const BeruEmberSpinner(size: 18)
                    : const Text('Pair with Code'),
              ),
            ),
            const SizedBox(width: 10),
            OutlinedButton.icon(
              onPressed: _busy
                  ? null
                  : () async {
                      final scanned = await widget.onScanQr();
                      if (scanned == null || scanned.isEmpty) return;
                      String code = scanned.trim();
                      String targetUrl = url;
                      try {
                        final parsed = jsonDecode(scanned);
                        if (parsed is Map && parsed['code'] != null) {
                          code = parsed['code'].toString().trim();
                          if (parsed['hub_url'] != null &&
                              parsed['hub_url'].toString().isNotEmpty) {
                            targetUrl = parsed['hub_url'].toString().trim();
                            _hubController.text = targetUrl;
                          }
                        } else if (parsed is Map && parsed['session_id'] != null) {
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Tap "Register as First Device" below first, then scan Desktop\'s QR from Devices.',
                                ),
                              ),
                            );
                          }
                          return;
                        }
                      } catch (_) {}
                      setState(() => _busy = true);
                      final ok = await widget.onPairWithCode(targetUrl, code);
                      if (mounted) {
                        setState(() => _busy = false);
                        if (ok) setState(() => _step = 3);
                      }
                    },
              icon: const Icon(Icons.qr_code_scanner),
              label: const Text('Scan QR'),
            ),
          ],
        ),
        const SizedBox(height: 20),
        const Divider(),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: _busy
                ? null
                : () async {
                    setState(() => _busy = true);
                    final ok = await widget.onRegisterFirst(url);
                    if (mounted) {
                      setState(() => _busy = false);
                      if (ok) setState(() => _step = 3);
                    }
                  },
            icon: const Icon(Icons.star_outline),
            label: const Text('Register as First Device'),
          ),
        ),
      ],
    );
  }

  Widget _buildPermissionStep(BeruPalette palette) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Permissions & Reliability',
            style: Theme.of(context).textTheme.headlineMedium),
        const SizedBox(height: 8),
        Text(
          'Grant runtime access for voice commands, call handling, SMS safety read-backs, and opt-in notification mirroring.',
          style: TextStyle(color: palette.textSecondary),
        ),
        const SizedBox(height: 16),
        Card(
          child: Column(
            children: [
              _permRow(palette, 'Microphone & Camera',
                  _permStatus['microphone'] == true),
              _permRow(palette, 'Phone Calls & Contacts',
                  _permStatus['phone'] == true),
              _permRow(palette, 'SMS Telephony', _permStatus['sms'] == true),
              _permRow(palette, 'Notification Listener',
                  _permStatus['notification_listener'] == true),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () async {
                  await widget.nativeBridge.requestPermissions();
                  await _refreshPermissions();
                },
                child: const Text('Grant Runtime Permissions'),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton(
              onPressed: () async {
                await widget.nativeBridge.openNotificationListenerSettings();
                await _refreshPermissions();
              },
              child: const Text('Notif Access'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'OEM Background Tip (ColorOS / MIUI / OneUI)',
                  style: TextStyle(
                      fontWeight: FontWeight.w700, color: palette.amber),
                ),
                const SizedBox(height: 6),
                Text(
                  'Disable battery optimization so Android does not kill OneBridge’s WebSocket connection when the screen is off.',
                  style: TextStyle(color: palette.textSecondary, fontSize: 13),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed:
                      widget.nativeBridge.openBatteryOptimizationSettings,
                  icon: const Icon(Icons.battery_saver_outlined),
                  label: const Text('Disable Battery Optimization'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 20),
        SizedBox(
          width: double.infinity,
          child: ElevatedButton(
            onPressed: () async {
              await widget.nativeBridge.startForegroundService();
              widget.onComplete();
            },
            child: const Text('Finish & Open OneBridge'),
          ),
        ),
      ],
    );
  }

  Widget _permRow(BeruPalette palette, String title, bool granted) {
    return ListTile(
      dense: true,
      leading: Icon(
        granted ? Icons.check_circle : Icons.radio_button_unchecked,
        color: granted ? palette.sage : palette.amber,
      ),
      title: Text(title, style: TextStyle(color: palette.textPrimary)),
      trailing: Text(
        granted ? 'Granted' : 'Pending',
        style: TextStyle(
            color: granted ? palette.sage : palette.textSecondary,
            fontWeight: FontWeight.w600),
      ),
    );
  }
}
