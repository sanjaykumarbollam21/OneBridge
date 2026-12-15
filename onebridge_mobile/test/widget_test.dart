import 'dart:async';
import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onebridge_mobile/files/send_files_screen.dart';
import 'package:onebridge_mobile/l10n/onebridge_localizations.dart';
import 'package:onebridge_mobile/main.dart';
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
import 'package:onebridge_mobile/widgets/acoustic_stage.dart';
import 'package:onebridge_mobile/widgets/onebridge_floating_nav_bar.dart';
import 'package:onebridge_mobile/widgets/onebridge_loaders.dart';
import 'package:onebridge_mobile/widgets/onebridge_orb.dart';
import 'package:onebridge_mobile/widgets/particle_sphere_orb.dart';
import 'package:onebridge_mobile/widgets/confirmation_card.dart';
import 'package:onebridge_mobile/widgets/onebridge_brand.dart';
import 'package:onebridge_mobile/widgets/pair_device_sheet.dart';

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
  });

  testWidgets('BeruApp renders onboarding when no credentials stored',
      (WidgetTester tester) async {
    await tester.pumpWidget(const BeruApp());
    await tester.pumpAndSettle();
    expect(find.text('OneBridge'), findsOneWidget);
    expect(find.text('Your Private Cross-Device Assistant'), findsOneWidget);
    expect(find.text('Get Started'), findsOneWidget);
  });

  testWidgets('OnboardingScreen advances to Hub URL step',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: BeruTheme.dark(),
        home: OnboardingScreen(
          initialHubUrl: 'http://192.168.1.10:8000',
          strings: const BeruStrings('en'),
          nativeBridge: BeruNativeBridgeService(),
          onSaveHubUrl: (_) async {},
          onRegisterFirst: (_) async => true,
          onPairWithCode: (_, __) async => true,
          onScanQr: () async => null,
          onComplete: () {},
        ),
      ),
    );
    expect(find.text('Step 1 of 4'), findsOneWidget);
    await tester.tap(find.text('Get Started'));
    await tester.pumpAndSettle();
    expect(find.text('Step 2 of 4'), findsOneWidget);
    expect(find.text('Connect to OneBridge Hub'), findsOneWidget);
  });

  testWidgets('PersonalizationScreen renders read-only offline state cleanly',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: BeruTheme.dark(),
        home: const PersonalizationScreen(hubBaseUrl: '', deviceToken: ''),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Personalization & Memory'), findsOneWidget);
    expect(find.textContaining('Read-only mode'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Delete Everything'), 200.0);
    expect(find.text('Delete Everything'), findsOneWidget);
  });

  testWidgets('BeruOrb renders all states and TalkBack semantics',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: BeruTheme.dark(),
        home: const Scaffold(
          body: Column(
            children: [
              BeruOrb(state: BeruOrbState.idle),
              BeruOrb(state: BeruOrbState.listening, amplitude: 0.7),
              BeruOrb(state: BeruOrbState.confirming, countdownProgress: 0.5),
            ],
          ),
        ),
      ),
    );
    expect(find.bySemanticsLabel('Voice Assistant Idle. Double tap to talk.'),
        findsOneWidget);
    expect(find.bySemanticsLabel('Listening. Speak your command now.'),
        findsOneWidget);
    expect(find.bySemanticsLabel('Awaiting confirmation.'), findsOneWidget);
  });

  testWidgets('ConfirmationCard masks phone number to last 4 digits',
      (WidgetTester tester) async {
    expect(maskPhoneLast4('+919876543210'), '3210');

    await tester.pumpWidget(
      MaterialApp(
        theme: BeruTheme.dark(),
        home: Scaffold(
          body: ConfirmationCard(
            item: const PendingConfirmationItem(
              confirmationId: 'conf-1',
              skill: 'send_sms',
              level: 'hard',
              target: 'phone',
              params: {
                'recipient': 'Mom',
                'number': '+919876543210',
                'text': 'On my way',
              },
              prompt:
                  'Confirm sending SMS to Mom (ending in 3210): "On my way"?',
            ),
            onConfirm: () {},
            onCancel: () {},
          ),
        ),
      ),
    );
    expect(find.textContaining('Mom ••••• 3210'), findsOneWidget);
    expect(find.textContaining('987654'), findsNothing);
    expect(find.text('Send SMS'), findsOneWidget);
  });

  testWidgets(
      'BeruFloatingNavBar renders 4 tabs and BeruLoaders render cleanly',
      (WidgetTester tester) async {
    int selected = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: BeruTheme.dark(),
        home: Scaffold(
          body: const Column(
            children: [
              BeruEmberSpinner(),
              BeruOrbitDots(),
              BeruWaveBars(),
              BeruSkeleton(height: 40),
              BeruProgressRing(progress: 0.65),
              BeruCountdownRing(progress: 0.5, remainingSeconds: 2),
              BeruPullRefresh(),
            ],
          ),
          bottomNavigationBar: BeruFloatingNavBar(
            currentIndex: selected,
            onTap: (i) => selected = i,
            items: const [
              BeruNavItem(label: 'Home', icon: Icons.mic_none),
              BeruNavItem(label: 'Devices', icon: Icons.devices),
              BeruNavItem(
                  label: 'Alerts', icon: Icons.notifications, badgeCount: 2),
              BeruNavItem(label: 'Settings', icon: Icons.settings),
            ],
          ),
        ),
      ),
    );
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Devices'), findsOneWidget);
    expect(find.text('Alerts'), findsOneWidget);
    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('65%'), findsOneWidget);

    const hi = BeruStrings('hi');
    expect(hi.appTitle, 'वनब्रिज असिस्टेंट');
    expect(hi.smsConfirmPrompt('Mom', '4321', 'Hi'), contains('4321'));
  });

  test(
      'BeruVoiceClient and BeruNativeBridgeService handle state and actions cleanly',
      () async {
    final states = <String>[];
    final voiceClient = BeruVoiceClient(
      hubBaseUrl: 'http://127.0.0.1:8000',
      deviceToken: 'tok',
      audioCapture: AudioCapture(),
      ttsPlayer: TTSPlayer(),
    )..onStateChange = states.add;

    voiceClient.handleIncomingMessage(jsonEncode({'type': 'listening'}));
    voiceClient.handleIncomingMessage(jsonEncode({'type': 'thinking'}));
    voiceClient.handleIncomingMessage(jsonEncode({'type': 'done'}));
    await Future<void>.delayed(Duration.zero);
    expect(states, ['listening', 'thinking', 'idle']);

    final startTe = BeruVoiceClient.buildVoiceStartPayload(language: 'te');
    expect(startTe['type'], 'voice_start');
    expect(startTe['language'], 'te');
    final startFallback = BeruVoiceClient.buildVoiceStartPayload(language: 'unknown');
    expect(startFallback['language'], 'auto');

    final bridge = BeruNativeBridgeService();
    final wa = await bridge.executeSkillAction(
        'send_whatsapp', {'recipient': 'Mom', 'message': 'Hi'});
    expect(wa['outcome'], 'opened_ui');
    expect(wa['result']['opened_whatsapp'], true);

    final waMissing = await bridge.executeSkillAction('send_whatsapp', {
      'recipient': 'Mom',
      'message': 'Hi',
      'whatsapp_installed': false,
    });
    expect(waMissing['status'], 'error');
    expect(waMissing['outcome'], 'unsupported');
    expect(waMissing['result']['missing'], 'WhatsApp');

    for (final s in ['wifi', 'bluetooth', 'data', 'mobile_data']) {
      final qs =
          await bridge.executeSkillAction('quick_settings', {'setting': s});
      expect(qs['outcome'], 'opened_ui');
      expect(qs['result']['status_text'], 'opened panel');
    }

    final brightDenied = await bridge.executeSkillAction(
        'quick_settings', {'setting': 'brightness', 'value': 70});
    expect(brightDenied['outcome'], 'permission_missing');
    expect(brightDenied['result']['missing'], 'WRITE_SETTINGS');

    final brightOk = await bridge.executeSkillAction('quick_settings',
        {'setting': 'brightness', 'value': 70, 'write_settings': true});
    expect(brightOk['outcome'], 'done');

    final qsUnknown =
        await bridge.executeSkillAction('quick_settings', {'setting': 'nfc'});
    expect(qsUnknown['outcome'], 'unsupported');

    final emergCall = await bridge.executeSkillAction(
        'make_call', {'recipient': '112', 'dial_only': true});
    expect(emergCall['outcome'], 'opened_ui');
    expect(emergCall['result']['dialer_only'], true);

    final lockUnsupported = await bridge.executeSkillAction('lock', {});
    expect(lockUnsupported['status'], 'error');
    expect(lockUnsupported['outcome'], 'unsupported');
    expect(lockUnsupported['result']['missing'], 'lock');

    final openWa = await bridge.executeSkillAction('open_app', {'app_name': 'WhatsApp'});
    expect(openWa['status'], 'ok');
    expect(openWa['outcome'], 'done');
    expect(openWa['result']['opened_app'], true);

    final openEmpty = await bridge.executeSkillAction('open_app', {'app_name': ''});
    expect(openEmpty['status'], 'error');
    expect(openEmpty['outcome'], 'unsupported');

    await bridge.showFileNotification(
      title: 'File received',
      body: 'notes.txt saved to Downloads/OneBridge',
    );

    final cap = AudioCapture();
    expect(await cap.startRecording(), true);
    await cap.stopRecording();
    cap.dispose();
  });

  testWidgets('OneBridgeBrandMark and center-orb BeruFloatingNavBar render',
      (WidgetTester tester) async {
    bool orbTapped = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: BeruTheme.light(),
        home: Scaffold(
          appBar: AppBar(title: const OneBridgeBrandMark()),
          bottomNavigationBar: BeruFloatingNavBar(
            currentIndex: 0,
            onTap: (_) {},
            onCenterOrbTap: () => orbTapped = true,
            items: const [
              BeruNavItem(label: 'Home', icon: Icons.home_outlined),
              BeruNavItem(label: 'Files', icon: Icons.folder_outlined),
              BeruNavItem(label: 'Devices', icon: Icons.devices_rounded),
              BeruNavItem(label: 'Settings', icon: Icons.settings_outlined),
            ],
          ),
        ),
      ),
    );
    expect(find.byType(OneBridgeBrandMark), findsOneWidget);
    expect(find.bySemanticsLabel('Activate OneBridge voice assistant'),
        findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Activate OneBridge voice assistant'));
    expect(orbTapped, true);
  });

  test('parseQrPairingPayload handles Desktop link, pair_code, URIs, and raw codes', () {
    final deskJson = parseQrPairingPayload(
      jsonEncode({
        'type': 'desktop_link',
        'session_id': 'ab12cd34',
        'hub_url': 'http://192.168.88.10:8000/',
      }),
      'http://127.0.0.1:8000',
    );
    expect(deskJson.sessionId, 'AB12CD34');
    expect(deskJson.hubUrl, 'http://192.168.88.10:8000');
    expect(deskJson.code, isEmpty);

    final codeJson = parseQrPairingPayload(
      jsonEncode({
        'type': 'pair_code',
        'code': 'xy98zw',
        'hub_url': 'http://192.168.88.10:8000',
        'host_device_id': '73ccafe5-ae16-4d32',
      }),
      '',
    );
    expect(codeJson.code, 'XY98ZW');
    expect(codeJson.hubUrl, 'http://192.168.88.10:8000');
    expect(codeJson.hostDeviceId, '73ccafe5-ae16-4d32');

    final uriLink = parseQrPairingPayload(
      'onebridge://link?session_id=deadbeef&hub=http://10.0.0.5:8000/',
      'http://127.0.0.1:8000',
    );
    expect(uriLink.sessionId, 'DEADBEEF');
    expect(uriLink.hubUrl, 'http://10.0.0.5:8000');

    final rawCode = parseQrPairingPayload('  q1w2e3  ', 'http://192.168.88.10:8000/');
    expect(rawCode.code, 'Q1W2E3');
    expect(rawCode.hubUrl, 'http://192.168.88.10:8000');
  });

  testWidgets('PairDeviceSheet toggles QR viewfinder and manual code input',
      (WidgetTester tester) async {
    String? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => Center(
              child: ElevatedButton(
                onPressed: () async {
                  result = await showModalBottomSheet<String>(
                    context: ctx,
                    isScrollControlled: true,
                    backgroundColor: Colors.transparent,
                    builder: (_) => const PairDeviceSheet(
                      scannerOverride: SizedBox.expand(),
                    ),
                  );
                },
                child: const Text('Open Scanner'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open Scanner'));
    await tester.pumpAndSettle();

    expect(find.text('Pair New Device'), findsOneWidget);
    expect(find.byTooltip('Toggle flash'), findsOneWidget);
    expect(find.text('Done'), findsOneWidget);

    await tester.tap(find.text('Having trouble? Enter pairing code'));
    await tester.pumpAndSettle();

    expect(find.text('PAIRING CODE'), findsOneWidget);
    expect(find.text('Scan QR code instead'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'wb6k2t');
    await tester.pumpAndSettle();

    expect(find.text('Pair'), findsOneWidget);
    await tester.tap(find.text('Pair'));
    await tester.pumpAndSettle();

    expect(result, 'WB6K2T');
  });

  test('BeruTheme configures subtle warm dividers and layered dark charcoal tokens', () {
    final lightDivider = BeruTheme.light().dividerTheme;
    final darkDivider = BeruTheme.dark().dividerTheme;
    expect(lightDivider.thickness, 0.75);
    expect(darkDivider.thickness, 0.75);
    expect(lightDivider.color, isNotNull);
    expect(darkDivider.color, isNotNull);

    // Light mode preserved exactly
    expect(BeruPalette.light.canvas, const Color(0xFFFBF8F2));
    expect(BeruPalette.light.surface, const Color(0xFFFFFDF9));
    expect(BeruPalette.light.accent, const Color(0xFFB8733E));

    // Dark mode uses strict black-and-white monochrome tokens
    expect(BeruPalette.dark.canvas, const Color(0xFF000000));
    expect(BeruPalette.dark.surface, const Color(0xFF111111));
    expect(BeruPalette.dark.elevated, const Color(0xFF1B1B1B));
    expect(BeruPalette.dark.textPrimary, const Color(0xFFFFFFFF));
    expect(BeruPalette.dark.textSecondary, const Color(0xFFB3B3B3));
    expect(BeruPalette.dark.accent, const Color(0xFFFFFFFF));
    expect(BeruPalette.dark.onAccent, const Color(0xFF000000));
  });

  testWidgets('AppPermissionsScreen lists only OneBridge-used permissions',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: BeruTheme.light(),
        home: AppPermissionsScreen(nativeBridge: BeruNativeBridgeService()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('App permissions'), findsOneWidget);
    for (final name in [
      'Camera',
      'Contacts',
      'Microphone',
      'Notifications',
      'Notifications access',
      'Phone',
      'SMS',
    ]) {
      await tester.scrollUntilVisible(find.text(name), 120.0);
      expect(find.text(name), findsOneWidget);
    }
    expect(find.text('Settings'), findsWidgets);
    expect(find.text('Allowed'), findsWidgets);

    // Unrelated permissions from the reference image must not appear
    expect(find.text('Device location'), findsNothing);
    expect(find.text('Nearby devices'), findsNothing);
    expect(find.text('Call logs'), findsNothing);
    expect(find.text('All files access'), findsNothing);
  });

  testWidgets('SendFilesScreen shows Phone Link preparing -> sent stages and help',
      (WidgetTester tester) async {
    final completer = Completer<void>();
    await tester.pumpWidget(
      MaterialApp(
        theme: BeruTheme.light(),
        home: SendFilesScreen(
          targetDeviceName: 'SanjayKumar (PC)',
          fileName: 'photo.jpg',
          pcOnline: true,
          performUpload: (onProgress) async {
            onProgress(0.0);
            await completer.future;
          },
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Send files'), findsOneWidget);
    expect(find.text('My devices'), findsOneWidget);
    expect(find.text('SanjayKumar (PC)'), findsOneWidget);
    expect(find.text('Preparing to send...'), findsOneWidget);
    expect(find.text("Can't find your device?"), findsOneWidget);
    expect(find.text('More about file sharing'), findsOneWidget);

    completer.complete();
    await tester.pumpAndSettle();

    expect(find.text('Sent photo.jpg!'), findsOneWidget);
    expect(find.text('Done'), findsOneWidget);
  });

  testWidgets('AcousticStage renders 3D dish stage in light, dark, and reduced motion',
      (WidgetTester tester) async {
    int taps = 0;
    for (final theme in [BeruTheme.light(), BeruTheme.dark()]) {
      for (final st in BeruOrbState.values) {
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: Scaffold(
              body: MediaQuery(
                data: MediaQueryData(
                    disableAnimations: st == BeruOrbState.idle ? false : true),
                child: Center(
                  child: AcousticStage(
                    state: st,
                    amplitude: 0.6,
                    child: BeruOrb(
                      state: st,
                      size: 148,
                      onTap: () => taps += 1,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.byType(AcousticStage), findsOneWidget);
        expect(find.byType(BeruOrb), findsOneWidget);
      }
    }

    await tester.pumpWidget(
      MaterialApp(
        theme: BeruTheme.dark(),
        home: Scaffold(
          body: Center(
            child: AcousticStage(
              state: BeruOrbState.idle,
              child: BeruOrb(
                state: BeruOrbState.idle,
                size: 148,
                onTap: () => taps += 1,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byType(BeruOrb));
    await tester.pump();
    expect(taps, 1);
  });

  testWidgets(
      'VoiceModeScreen renders all voice states, suggestions, and dismisses cleanly',
      (WidgetTester tester) async {
    final notifier = ValueNotifier<VoiceModeViewState>(
      const VoiceModeViewState(
        orbState: BeruOrbState.idle,
        connectionStatus: 'connected',
      ),
    );
    String? tappedSuggestion;
    int dismissedCount = 0;

    await tester.pumpWidget(
      MaterialApp(
        theme: BeruTheme.light(),
        home: Builder(
          builder: (ctx) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () {
                  Navigator.push(
                    ctx,
                    MaterialPageRoute<void>(
                      builder: (_) => VoiceModeScreen(
                        stateListenable: notifier,
                        onOrbTap: () {},
                        onSuggestionTap: (s) => tappedSuggestion = s,
                        onConfirmPending: () {},
                        onCancelPending: () {},
                        onDismiss: () => dismissedCount += 1,
                      ),
                    ),
                  );
                },
                child: const Text('Open Voice'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open Voice'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(find.text('Idle'), findsOneWidget);
    expect(find.text('How can I help?'), findsOneWidget);
    expect(find.text('Lock PC'), findsOneWidget);
    expect(find.text('Read notifications'), findsOneWidget);
    expect(find.text('Set volume to 50'), findsOneWidget);

    notifier.value = notifier.value.copyWith(
      orbState: BeruOrbState.listening,
      liveTranscript: 'Lock my PC',
    );
    await tester.pump();
    expect(find.text('Listening'), findsOneWidget);
    expect(find.text('Listening...'), findsOneWidget);
    expect(find.text('"Lock my PC"'), findsOneWidget);

    notifier.value = notifier.value.copyWith(orbState: BeruOrbState.thinking);
    await tester.pump();
    expect(find.text('Thinking'), findsOneWidget);

    notifier.value = notifier.value.copyWith(
      orbState: BeruOrbState.speaking,
      assistantReply: 'Locked Windows PC.',
    );
    await tester.pump();
    expect(find.text('Speaking'), findsOneWidget);
    expect(find.text('Locked Windows PC.'), findsOneWidget);

    notifier.value = notifier.value.copyWith(orbState: BeruOrbState.executing);
    await tester.pump();
    expect(find.text('Success'), findsOneWidget);
    expect(find.text('Done'), findsOneWidget);

    notifier.value = notifier.value.copyWith(orbState: BeruOrbState.error);
    await tester.pump();
    expect(find.text('Error'), findsOneWidget);

    await tester.tap(find.text('Lock PC'));
    await tester.pump();
    expect(tappedSuggestion, 'Lock PC');

    await tester.tap(find.byTooltip('Close Voice Mode'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(dismissedCount, 1);
    expect(find.text('Open Voice'), findsOneWidget);
    notifier.dispose();
  });

  testWidgets(
      'Home Continuity Dashboard and Center Mic open VoiceModeScreen without changing tab',
      (WidgetTester tester) async {
    FlutterSecureStorage.setMockInitialValues({
      'hub_url': 'http://127.0.0.1:8000',
      'device_token': 'tok-test-123',
      'device_id': 'dev-test-1',
    });

    await tester.pumpWidget(const BeruApp());
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();

    // Home shows Continuity Dashboard + secondary Tap to talk card
    expect(find.text('OneBridge continuity'), findsOneWidget);
    expect(find.text('Tap to talk'), findsOneWidget);
    expect(find.text('Continue across devices'), findsOneWidget);

    // Switch to Devices tab (index 2)
    await tester.tap(find.text('Devices'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Pair a new device'), findsOneWidget);

    // Tap Center Mic button -> opens full-screen VoiceModeScreen
    await tester.tap(find.bySemanticsLabel('Activate OneBridge voice assistant'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byType(VoiceModeScreen), findsOneWidget);

    // Dismiss VoiceModeScreen -> remains on Devices tab (not switched to Home)
    await tester.tap(find.byTooltip('Close Voice Mode'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byType(VoiceModeScreen), findsNothing);
    expect(find.text('Pair a new device'), findsOneWidget);
  });

  testWidgets(
      'PairingScannerScreen renders clean OneBridge layout, status lifecycle, manual fallback, and error states',
      (WidgetTester tester) async {
    Future<PairingAttemptResult> Function(String)? responder;
    bool? popResult;

    await tester.pumpWidget(
      MaterialApp(
        theme: BeruTheme.light(),
        home: Scaffold(
          body: Builder(
            builder: (ctx) => Center(
              child: ElevatedButton(
                onPressed: () async {
                  popResult = await Navigator.of(ctx).push<bool>(
                    MaterialPageRoute(
                      builder: (_) => PairingScannerScreen(
                        initialCameraPermissionGranted: true,
                        successAutoPopDelay: const Duration(milliseconds: 100),
                        scannerBuilder: (onDetect) => Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              TextButton(
                                onPressed: () => onDetect('BAD-QR'),
                                child: const Text('Sim Invalid'),
                              ),
                              TextButton(
                                onPressed: () => onDetect('NET-ERR'),
                                child: const Text('Sim Network'),
                              ),
                              TextButton(
                                onPressed: () => onDetect('EXPIRED-QR'),
                                child: const Text('Sim Expired'),
                              ),
                              TextButton(
                                onPressed: () => onDetect('VALID-QR'),
                                child: const Text('Sim Valid'),
                              ),
                            ],
                          ),
                        ),
                        onSubmitPairing: (payload) => responder!(payload),
                      ),
                    ),
                  );
                },
                child: const Text('Launch Scanner'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Launch Scanner'));
    await tester.pumpAndSettle();

    expect(find.text('Pair device'), findsOneWidget);
    expect(find.byTooltip('Back'), findsOneWidget);
    expect(find.text('Scan the QR code on your PC'), findsOneWidget);
    expect(
      find.text('Open OneBridge on your Windows PC and show the pairing QR'),
      findsOneWidget,
    );
    expect(find.text('Looking for QR code…'), findsOneWidget);
    expect(find.text('Enter code instead'), findsOneWidget);
    expect(
      find.text('Both devices must be on the same Wi-Fi network'),
      findsOneWidget,
    );
    expect(find.textContaining('4.0'), findsNothing);
    expect(find.textContaining('absent'), findsNothing);
    expect(find.byIcon(Icons.zoom_in), findsNothing);
    expect(find.byIcon(Icons.zoom_out), findsNothing);

    final stageSize = tester.getSize(find.byKey(const ValueKey('pairing_camera_stage')));
    expect(stageSize.width, closeTo(stageSize.height, 0.5));
    expect(stageSize.width, lessThanOrEqualTo(316.0));
    final scanRect = PairingScannerScreen.computeScanWindowRect(stageSize);
    expect(scanRect.width / stageSize.width, greaterThanOrEqualTo(0.86));
    expect(scanRect.center.dx, closeTo(stageSize.width / 2, 0.5));
    expect(scanRect.center.dy, closeTo(stageSize.height / 2, 0.5));
    expect(find.byKey(const ValueKey('pairing_scan_overlay')), findsOneWidget);
    expect(
      PairingScannerScreen.scanScrimOpacity(isDark: false),
      greaterThanOrEqualTo(0.80),
    );
    expect(
      PairingScannerScreen.scanScrimOpacity(isDark: true),
      greaterThanOrEqualTo(0.84),
    );

    // Invalid QR state + Scan again reset
    responder = (_) async => const PairingAttemptResult.invalidQr();
    await tester.tap(find.text('Sim Invalid'));
    await tester.pumpAndSettle();
    expect(find.text('Invalid QR'), findsOneWidget);
    await tester.tap(find.text('Scan again'));
    await tester.pumpAndSettle();
    expect(find.text('Looking for QR code…'), findsOneWidget);

    // Network error state
    responder = (_) async => const PairingAttemptResult.networkError();
    await tester.tap(find.text('Sim Network'));
    await tester.pumpAndSettle();
    expect(find.text('Network error'), findsOneWidget);
    await tester.tap(find.text('Scan again'));
    await tester.pumpAndSettle();

    // Expired code state
    responder = (_) async => const PairingAttemptResult.expiredCode();
    await tester.tap(find.text('Sim Expired'));
    await tester.pumpAndSettle();
    expect(
      find.text('Code expired – generate a new one on PC'),
      findsOneWidget,
    );
    await tester.tap(find.text('Scan again'));
    await tester.pumpAndSettle();

    // Toggle manual code entry and back
    await tester.tap(find.text('Enter code instead'));
    await tester.pumpAndSettle();
    expect(find.text('6-CHARACTER CODE'), findsOneWidget);
    expect(find.text('Scan QR code instead'), findsOneWidget);
    await tester.tap(find.text('Scan QR code instead'));
    await tester.pumpAndSettle();
    expect(find.text('Looking for QR code…'), findsOneWidget);

    // Connecting -> Paired successfully -> auto-navigate back
    final completer = Completer<PairingAttemptResult>();
    responder = (_) => completer.future;
    await tester.tap(find.text('Sim Valid'));
    await tester.pump();
    expect(find.text('QR detected – connecting…'), findsOneWidget);

    completer.complete(const PairingAttemptResult.success('SanjayKumar (PC)'));
    await tester.pump();
    expect(find.text('Paired successfully'), findsOneWidget);
    expect(find.text('SanjayKumar (PC)'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 150));
    await tester.pumpAndSettle();
    expect(popResult, isTrue);
    expect(find.text('Launch Scanner'), findsOneWidget);
  });

  testWidgets(
      'PairingScannerScreen handles camera permission denied and manual fallback',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: BeruTheme.dark(),
        home: const PairingScannerScreen(
          initialCameraPermissionGranted: false,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Camera access needed'), findsOneWidget);
    expect(find.text('Allow camera'), findsOneWidget);
    expect(find.text('Open settings'), findsOneWidget);
    expect(find.text('Enter code instead'), findsOneWidget);

    await tester.tap(find.text('Enter code instead'));
    await tester.pumpAndSettle();
    expect(find.text('6-CHARACTER CODE'), findsOneWidget);
  });

  testWidgets('Home header greets user by local profile name or falls back to Hello',
      (WidgetTester tester) async {
    FlutterSecureStorage.setMockInitialValues({
      'hub_url': 'http://127.0.0.1:8000',
      'device_token': 'tok-greeting-1',
      'device_id': 'dev-greeting-1',
    });
    final statusNotifier = ValueNotifier<String>('connected');
    addTearDown(statusNotifier.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: BeruTheme.dark(),
        home: BeruHomePage(
          connectionStatusNotifierForTest: statusNotifier,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();

    expect(find.text('Hello'), findsOneWidget);
    expect(find.text('Everything is connected'), findsNothing);
    expect(find.text('Ready on your network'), findsNothing);

    // Edit display name from Settings -> Local profile
    await tester.tap(
      find.descendant(
        of: find.byType(BeruFloatingNavBar),
        matching: find.text('Settings'),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.text('Local profile'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await tester.enterText(
      find.byKey(const ValueKey('profile_name_input')),
      'Sanjay',
    );
    await tester.tap(find.text('Save'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(
      find.descendant(
        of: find.byType(BeruFloatingNavBar),
        matching: find.text('Home'),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('Hello, Sanjay'), findsOneWidget);
  });

  testWidgets(
      'Files tab shows full-content offline state, keeps recent transfers tappable, and restores when online',
      (WidgetTester tester) async {
    FlutterSecureStorage.setMockInitialValues({
      'hub_url': 'http://127.0.0.1:8000',
      'device_token': 'tok-files-1',
      'device_id': 'dev-files-1',
      'profile_name': 'Sanjay',
    });
    final statusNotifier = ValueNotifier<String>('offline');
    addTearDown(statusNotifier.dispose);
    Map<String, String>? openedTransfer;

    await tester.pumpWidget(
      MaterialApp(
        theme: BeruTheme.dark(),
        home: BeruHomePage(
          connectionStatusNotifierForTest: statusNotifier,
          initialRecentTransfersForTest: const [
            {
              'id': 'tr-local-1',
              'name': 'report.pdf',
              'direction': 'received',
              'status': 'Received',
              'detail': 'Download/OneBridge/report.pdf',
              'path': 'Download/OneBridge/report.pdf',
            },
            {
              'id': 'tr-sent-1',
              'name': 'notes.txt',
              'direction': 'sent',
              'status': 'Delivered',
              'detail': 'Delivered to PC',
              'path': '/data/user/0/com.onebridge.assistant/cache/notes.txt',
            },
          ],
          onOpenTransferForTest: (t) => openedTransfer = t,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();

    // Switch to Files tab
    await tester.tap(
      find.descendant(
        of: find.byType(BeruFloatingNavBar),
        matching: find.text('Files'),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.byKey(const ValueKey('files_offline_state')), findsOneWidget);
    expect(find.byIcon(Icons.wifi_off_rounded), findsOneWidget);
    expect(find.text('You are offline'), findsOneWidget);
    expect(find.text('You can’t send files while disconnected.'), findsOneWidget);
    expect(find.text('Send files'), findsNothing);
    expect(find.text('Browse PC'), findsNothing);
    expect(find.text('Recent transfers'), findsOneWidget);
    expect(find.text('report.pdf'), findsOneWidget);
    expect(find.text('notes.txt'), findsOneWidget);
    expect(find.text('Delivered to PC'), findsOneWidget);
    expect(find.text('DELIVERED'), findsOneWidget);

    // Redirect button appears only for received files, not sent/delivered-to-PC files
    expect(find.byKey(const ValueKey('open_location_tr-local-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('open_location_tr-sent-1')), findsNothing);

    // Recent received file redirect button opens its location while offline
    await tester.tap(find.byKey(const ValueKey('open_location_tr-local-1')));
    await tester.pump();
    expect(openedTransfer?['id'], 'tr-local-1');

    // Back online -> full offline state disappears and send/browse actions restore
    statusNotifier.value = 'connected';
    await tester.pump();

    expect(find.byKey(const ValueKey('files_offline_state')), findsNothing);
    expect(find.text('You are offline'), findsNothing);
    final restoredSendInkWell = tester.widget<InkWell>(
      find.ancestor(
        of: find.text('Send files'),
        matching: find.byType(InkWell),
      ),
    );
    final restoredBrowseInkWell = tester.widget<InkWell>(
      find.ancestor(
        of: find.text('Browse PC'),
        matching: find.byType(InkWell),
      ),
    );
    expect(restoredSendInkWell.onTap, isNotNull);
    expect(restoredBrowseInkWell.onTap, isNotNull);
  });

  testWidgets(
      'VoiceModeScreen uses static-until-listening-or-thinking ParticleSphereOrb in dark mode only',
      (WidgetTester tester) async {
    final notifier = ValueNotifier<VoiceModeViewState>(
      const VoiceModeViewState(orbState: BeruOrbState.idle),
    );
    addTearDown(notifier.dispose);

    // Home in dark mode must still keep BeruOrb + AcousticStage
    FlutterSecureStorage.setMockInitialValues({
      'hub_url': 'http://127.0.0.1:8000',
      'device_token': 'tok-dark-orb',
      'device_id': 'dev-dark-orb',
    });
    final connNotifier = ValueNotifier<String>('connected');
    addTearDown(connNotifier.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: BeruTheme.dark(),
        home: BeruHomePage(connectionStatusNotifierForTest: connNotifier),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byType(BeruOrb), findsOneWidget);
    expect(find.byType(ParticleSphereOrb), findsNothing);

    // Dark-mode full-screen VoiceModeScreen renders ParticleSphereOrb instead of BeruOrb
    await tester.pumpWidget(
      MaterialApp(
        theme: BeruTheme.dark(),
        home: VoiceModeScreen(
          stateListenable: notifier,
          onOrbTap: () {},
          onSuggestionTap: (_) {},
          onConfirmPending: () {},
          onCancelPending: () {},
          onDismiss: () {},
        ),
      ),
    );
    await tester.pump();

    expect(find.byKey(const ValueKey('voice_mode_particle_orb')), findsOneWidget);
    expect(find.byType(ParticleSphereOrb), findsOneWidget);
    expect(find.byType(BeruOrb), findsNothing);

    final orbState = tester.state<ParticleSphereOrbState>(
      find.byType(ParticleSphereOrb),
    );
    // Static in idle
    expect(orbState.isAnimatingRotation, isFalse);
    final idleAngle = orbState.currentAngleRadians;
    await tester.pump(const Duration(milliseconds: 500));
    expect(orbState.currentAngleRadians, idleAngle);

    // Rotates while listening
    notifier.value = notifier.value.copyWith(orbState: BeruOrbState.listening);
    await tester.pump();
    expect(orbState.isAnimatingRotation, isTrue);
    await tester.pump(const Duration(milliseconds: 300));
    expect(orbState.currentAngleRadians, greaterThan(0.0));

    // Rotates while thinking
    notifier.value = notifier.value.copyWith(orbState: BeruOrbState.thinking);
    await tester.pump();
    expect(orbState.isAnimatingRotation, isTrue);

    // Static again in speaking / normal states
    notifier.value = notifier.value.copyWith(orbState: BeruOrbState.speaking);
    await tester.pump();
    expect(orbState.isAnimatingRotation, isFalse);
  });

  test('BeruNativeBridgeService get_battery and open_website handle valid and unsafe inputs', () async {
    final bridge = BeruNativeBridgeService();
    final res = await bridge.executeSkillAction('get_battery', {});
    expect(res['status'], 'ok');
    expect(res['outcome'], 'done');
    expect(res['result']['battery_pct'], isA<int>());
    expect(res['result']['wifi_connected'], isA<bool>());

    final siteOk = await bridge.executeSkillAction('open_website', {'url': 'github.com'});
    expect(siteOk['status'], 'ok');
    expect(siteOk['result']['opened_website'], isTrue);
    expect(siteOk['result']['host'], 'github.com');

    final siteBad = await bridge.executeSkillAction('open_website', {'url': 'javascript:alert(1)'});
    expect(siteBad['status'], 'error');
  });

  test('BeruVoiceClient hardens ducking, language normalization, and cancel state', () async {
    int fakeNow = 1000;
    final cap = AudioCapture();
    final tts = TTSPlayer();
    final events = <String>[];
    final vc = BeruVoiceClient(
      hubBaseUrl: '',
      deviceToken: '',
      audioCapture: cap,
      ttsPlayer: tts,
      echoCooldownMs: 450,
      nowMsFn: () => fakeNow,
    )..onStateChange = events.add;

    // Missing credentials fails fast with clean error without hanging
    await vc.startVoiceSession();
    expect(vc.isBusy, isFalse);
    expect(events.last, contains('error:'));

    // Language normalization clamps unsupported hints to 'auto'
    expect(BeruVoiceClient.normalizeLanguageHint('te'), 'te');
    expect(BeruVoiceClient.normalizeLanguageHint('HI'), 'hi');
    expect(BeruVoiceClient.normalizeLanguageHint('fr'), 'auto');

    // TTS reply triggers cooldown ducking and expires cleanly
    vc.setSessionActiveForTest(true);
    vc.handleIncomingMessage(jsonEncode({
      'type': 'reply',
      'text': 'Done.',
      'speak': true,
      'tts': 'client',
      'expect_reply': true,
      'action': 'none',
    }));
    await Future<void>.delayed(Duration.zero);
    expect(vc.isMicDucked(), isTrue);
    fakeNow += 500;
    expect(vc.isMicDucked(), isFalse);

    vc.cancelSession();
    expect(vc.isBusy, isFalse);
    expect(events.last, 'idle');
    cap.dispose();
  });

  testWidgets(
      'Screen mirroring requires explicit consent, shows persistent privacy banner, and stops immediately',
      (WidgetTester tester) async {
    FlutterSecureStorage.setMockInitialValues({
      'hub_url': 'http://127.0.0.1:8000',
      'device_token': 'tok-mirror-1',
      'device_id': 'dev-phone-1',
    });
    final statusNotifier = ValueNotifier<String>('connected');
    addTearDown(statusNotifier.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: BeruTheme.light(),
        home: BeruHomePage(
          connectionStatusNotifierForTest: statusNotifier,
          initialOnlineDevicesForTest: const [
            {'id': 'pc-device-1234', 'name': 'SanjayPC', 'platform': 'windows'},
          ],
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();

    // Go to Devices tab
    await tester.tap(
      find.descendant(
        of: find.byType(BeruFloatingNavBar),
        matching: find.text('Devices'),
      ),
    );
    await tester.pump(const Duration(milliseconds: 250));

    // Scroll Devices tab down to Screen mirroring control row
    final devicesListView = find.byWidgetPredicate(
      (w) => w is ListView && w.physics is AlwaysScrollableScrollPhysics,
    ).last;
    await tester.drag(devicesListView, const Offset(0, -360));
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.text('Screen mirroring'), findsOneWidget);
    expect(find.byKey(const ValueKey('screen_mirror_privacy_banner')), findsNothing);

    // Toggle Screen mirroring ON -> must show explicit consent dialog
    final screenMirrorSwitch = find.descendant(
      of: find.ancestor(
        of: find.text('Screen mirroring'),
        matching: find.byType(Row),
      ),
      matching: find.byType(Switch),
    );
    await tester.tap(screenMirrorSwitch);
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Share screen (View-only)?'), findsOneWidget);
    expect(find.textContaining('View-only mode'), findsOneWidget);

    // Decline first -> privacy banner stays off
    await tester.tap(find.byKey(const ValueKey('mirror_consent_decline_btn')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('screen_mirror_privacy_banner')), findsNothing);

    // Toggle ON again and accept -> persistent privacy banner appears
    await tester.tap(screenMirrorSwitch);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const ValueKey('mirror_consent_allow_btn')));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byKey(const ValueKey('screen_mirror_privacy_banner')), findsOneWidget);
    expect(
      find.text('Sharing screen (View-only) with SanjayPC'),
      findsOneWidget,
    );

    // Switch back to Home tab -> persistent privacy indicator remains visible
    await tester.tap(
      find.descendant(
        of: find.byType(BeruFloatingNavBar),
        matching: find.text('Home'),
      ),
    );
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byKey(const ValueKey('screen_mirror_privacy_banner')), findsOneWidget);

    // Tap Stop -> immediately disappears
    await tester.tap(find.byKey(const ValueKey('screen_mirror_stop_btn')));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byKey(const ValueKey('screen_mirror_privacy_banner')), findsNothing);
  });
}
