import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:beru_mobile/l10n/beru_localizations.dart';
import 'package:beru_mobile/main.dart';
import 'package:beru_mobile/theme/beru_theme.dart';
import 'package:beru_mobile/widgets/beru_floating_nav_bar.dart';
import 'package:beru_mobile/widgets/beru_loaders.dart';
import 'package:beru_mobile/widgets/beru_orb.dart';
import 'package:beru_mobile/widgets/confirmation_card.dart';

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
  });

  testWidgets('BeruApp renders onboarding when no credentials stored', (WidgetTester tester) async {
    await tester.pumpWidget(const BeruApp());
    await tester.pumpAndSettle();
    expect(find.text('Beru Assistant'), findsOneWidget);
    expect(find.text('Your Private Cross-Device Assistant'), findsOneWidget);
    expect(find.text('Get Started'), findsOneWidget);
  });

  testWidgets('BeruOrb renders all states and TalkBack semantics', (WidgetTester tester) async {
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
    expect(find.bySemanticsLabel('Voice Assistant Idle. Double tap to talk.'), findsOneWidget);
    expect(find.bySemanticsLabel('Listening. Speak your command now.'), findsOneWidget);
    expect(find.bySemanticsLabel('Awaiting confirmation.'), findsOneWidget);
  });

  testWidgets('ConfirmationCard masks phone number to last 4 digits', (WidgetTester tester) async {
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
              prompt: 'Confirm sending SMS to Mom (ending in 3210): "On my way"?',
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

  testWidgets('BeruFloatingNavBar renders 4 tabs and BeruLoaders render cleanly', (WidgetTester tester) async {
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
              BeruNavItem(label: 'Alerts', icon: Icons.notifications, badgeCount: 2),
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
    expect(hi.appTitle, 'बेरू असिस्टेंट');
    expect(hi.smsConfirmPrompt('Mom', '4321', 'Hi'), contains('4321'));
  });
}
