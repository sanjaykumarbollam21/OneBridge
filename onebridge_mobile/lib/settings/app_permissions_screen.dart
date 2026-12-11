import 'package:material_ui/material_ui.dart';
import 'package:onebridge_mobile/services/native_bridge.dart';
import 'package:onebridge_mobile/theme/onebridge_theme.dart';

class _PermissionItemSpec {
  final String key;
  final String title;
  final String description;
  final IconData icon;
  final bool isNotificationListener;

  const _PermissionItemSpec({
    required this.key,
    required this.title,
    required this.description,
    required this.icon,
    this.isNotificationListener = false,
  });
}

/// Lists only the Android permissions required by OneBridge, with live Allowed /
/// Not allowed state and direct Settings / grant actions.
class AppPermissionsScreen extends StatefulWidget {
  final BeruNativeBridgeService nativeBridge;

  const AppPermissionsScreen({
    super.key,
    required this.nativeBridge,
  });

  @override
  State<AppPermissionsScreen> createState() => _AppPermissionsScreenState();
}

class _AppPermissionsScreenState extends State<AppPermissionsScreen>
    with WidgetsBindingObserver {
  static const List<_PermissionItemSpec> _items = [
    _PermissionItemSpec(
      key: 'camera',
      title: 'Camera',
      description: 'Used to scan QR codes to pair your phone with Windows PC',
      icon: Icons.camera_alt_outlined,
    ),
    _PermissionItemSpec(
      key: 'contacts',
      title: 'Contacts',
      description: 'Used to resolve contact names when making calls or sending SMS',
      icon: Icons.people_outline_rounded,
    ),
    _PermissionItemSpec(
      key: 'microphone',
      title: 'Microphone',
      description: 'Used for push-to-talk voice commands on this phone',
      icon: Icons.mic_none_rounded,
    ),
    _PermissionItemSpec(
      key: 'notifications',
      title: 'Notifications',
      description: 'Used to keep the background continuity service running reliably',
      icon: Icons.notifications_none_rounded,
    ),
    _PermissionItemSpec(
      key: 'notification_listener',
      title: 'Notifications access',
      description:
          'Used to mirror, reply to, and dismiss notifications on your PC',
      icon: Icons.notifications_active_outlined,
      isNotificationListener: true,
    ),
    _PermissionItemSpec(
      key: 'phone',
      title: 'Phone',
      description:
          'Used to relay incoming calls and manage calls from your PC',
      icon: Icons.phone_outlined,
    ),
    _PermissionItemSpec(
      key: 'sms',
      title: 'SMS',
      description: 'Used to send user-confirmed SMS messages from your PC',
      icon: Icons.sms_outlined,
    ),
  ];

  Map<String, bool> _status = {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadStatus();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _loadStatus();
    }
  }

  Future<void> _loadStatus() async {
    final map = await widget.nativeBridge.checkPermissionStatus();
    if (!mounted) return;
    setState(() {
      _status = map;
      _loading = false;
    });
  }

  Future<void> _openItemSettings(_PermissionItemSpec item) async {
    if (item.isNotificationListener) {
      await widget.nativeBridge.openNotificationListenerSettings();
    } else {
      await widget.nativeBridge.openAppSettings();
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = BeruPalette.of(context);
    final hasMissingRuntime = _items.any(
      (i) => !i.isNotificationListener && _status[i.key] != true,
    );

    return Scaffold(
      appBar: AppBar(title: const Text('App permissions')),
      body: RefreshIndicator(
        color: palette.accent,
        backgroundColor: palette.surface,
        onRefresh: _loadStatus,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
          children: [
            Text(
              'OneBridge requires these permissions on your device to enable cross-device continuity features. You can adjust your preferences at any time in system settings.',
              style: TextStyle(
                color: palette.textSecondary,
                fontSize: 13,
                height: 1.4,
              ),
            ),
            if (!_loading && hasMissingRuntime) ...[
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () async {
                    await widget.nativeBridge.requestPermissions();
                    await _loadStatus();
                  },
                  icon: const Icon(Icons.verified_user_outlined, size: 18),
                  label: const Text('Request missing permissions'),
                ),
              ),
            ],
            const SizedBox(height: 14),
            ..._items.map((item) {
              final allowed = _status[item.key] == true;
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 11),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 2, right: 16),
                      child: Icon(
                        item.icon,
                        size: 22,
                        color: palette.textSecondary,
                      ),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.title,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: palette.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            item.description,
                            style: TextStyle(
                              fontSize: 13,
                              color: palette.textSecondary,
                              height: 1.35,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            _loading
                                ? 'Checking...'
                                : (allowed ? 'Allowed' : 'Not allowed'),
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: _loading
                                  ? palette.textMuted
                                  : (allowed
                                      ? palette.sage
                                      : palette.terracotta),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(84, 34),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 6),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(20),
                        ),
                        side: BorderSide(color: palette.accent.withValues(alpha: 0.7)),
                        foregroundColor: palette.accent,
                      ),
                      onPressed: () => _openItemSettings(item),
                      child: const Text('Settings',
                          style: TextStyle(
                              fontSize: 12, fontWeight: FontWeight.w600)),
                    ),
                  ],
                ),
              );
            }),
          ],
        ),
      ),
    );
  }
}
