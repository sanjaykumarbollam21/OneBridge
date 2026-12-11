# OneBridge Mobile — Android Client (Flutter)

The Android client for OneBridge. A Flutter app with Kotlin native integration, featuring a warm editorial design system, guided onboarding, voice capture, telephony skills, notification mirroring, and bidirectional Hub communication over LAN WebSocket.

---

## Features

- **Warm Design System** — Espresso/Caramel palette, WCAG 2.1 AA contrast, 55 design tokens
- **Ember Orb** — 9-state animated voice indicator (idle → listening → thinking → speaking → …)
- **7-Step Onboarding** — Hub connection, device pairing, permissions, OEM battery fix, try-it, done
- **Voice Input** — Push-to-Talk + Tap-to-Talk ("Hey OneBridge" / legacy "Hey Beru" wake phrase stripping), Silero VAD, full-duplex streaming STT
- **TTS** — Native Android TextToSpeech with fallback to Hub Piper TTS
- **Phone Skills** — `make_call` (ACTION_CALL with dial fallback), `send_whatsapp` (wa.me deep link + optional AccessibilityService auto-send)
- **System Skills** — `set_timer` (AlarmClock), `toggle_dnd` (NotificationManager), `quick_settings` (brightness direct, WiFi/BT/data/airplane via Settings panel), `media_control` (AudioManager key dispatch), `add_calendar_event` (CalendarContract), `navigate_to` (Google Maps intent)
- **Notification Mirroring** — Low-overhead listener with sensitive-app allowlist filtering
- **File Transfer** — Scoped-storage file sender, AES-128 encrypted chunked upload
- **Clipboard Sync** — Share sheet / quick tile clipboard trigger
- **Session Handover** — `continue_on_device` skill to migrate tasks to/from PC
- **OEM Battery Fix** — Tailored background-kill guidance for Realme/ColorOS, Xiaomi/HyperOS, Samsung, OnePlus, Vivo

---

## Project Structure

```
onebridge_mobile/
├── lib/
│   ├── main.dart                        # App entry point, theme, router
│   ├── design/                          # BeruColors, BeruOrb, BeruFloatingNavBar, loaders
│   ├── onboarding/                      # 7-step onboarding screens
│   │   ├── welcome_screen.dart
│   │   ├── hub_connection_screen.dart
│   │   ├── pair_or_register_screen.dart
│   │   ├── permission_wizard_screen.dart
│   │   ├── battery_background_screen.dart
│   │   ├── try_it_screen.dart
│   │   └── done_screen.dart
│   ├── voice/                           # Wake word, VAD, STT, TTS
│   ├── skills/                          # Flutter-side skill bridge
│   ├── files/                           # Scoped-storage search, transfer client
│   ├── clipboard/                       # Clipboard sync action
│   ├── handover/                        # Session handover client
│   ├── settings/                        # Personalization screen
│   └── wake/                            # Wake claim client
├── android/
│   ├── app/src/main/
│   │   ├── kotlin/com/onebridge/assistant/
│   │   │   ├── MainActivity.kt               # Flutter activity, method channel setup
│   │   │   ├── OneBridgeNativeBridge.kt      # Event channels: audio, notifications, calls
│   │   │   ├── OneBridgeTelephonyActions.kt  # Native skill execution (call, WhatsApp, timer, …)
│   │   │   ├── OneBridgeNotificationListener.kt
│   │   │   └── BootReceiver.kt               # Restart background service after reboot
│   │   ├── AndroidManifest.xml
│   │   └── res/
│   └── app/build.gradle.kts
├── test/
│   ├── onboarding_test.dart             # Widget tests for all 7 onboarding steps
│   └── widget_test.dart
└── pubspec.yaml
```

---

## Building

### Debug APK

```bash
flutter pub get
flutter build apk --debug
```

Install on device:

```bash
adb install -r build/app/outputs/flutter-apk/app-debug.apk
```

### Release APK

Release builds require a signing key. Create `android/key.properties`:

```properties
storePassword=<your-store-password>
keyPassword=<your-key-password>
keyAlias=<your-key-alias>
storeFile=<absolute-path-to-keystore.jks>
```

Then build:

```bash
flutter build apk --release --no-tree-shake-icons
```

---

## Running Tests

```bash
# Flutter unit + widget tests (excluding golden file assertions)
flutter test --exclude-tags golden

# Full test suite including goldens
flutter test

# Static analysis
flutter analyze

# Android JVM unit tests
cd android
./gradlew testDebugUnitTest
```

---

## Permissions

The app requests the following permissions, all skippable in the permission wizard:

| Permission | Purpose |
|---|---|
| `RECORD_AUDIO` | Voice capture for STT |
| `BIND_NOTIFICATION_LISTENER_SERVICE` | Notification mirroring |
| `CALL_PHONE` | Direct call intent (falls back to dial) |
| `READ_CONTACTS` | Contact name resolution (on-device only) |
| `SEND_SMS` | SMS skill |
| `ACCESS_NOTIFICATION_POLICY` | Do Not Disturb toggle |
| `WRITE_SETTINGS` | Brightness control |
| `READ/WRITE_CALENDAR` | Calendar event creation |
| `BIND_ACCESSIBILITY_SERVICE` | Optional: WhatsApp auto-send (OFF by default) |

---

## Skills Requiring a Real Device

The following behaviours can only be verified on physical hardware:

| Skill | Requirement |
|---|---|
| `make_call` ACTION_CALL | CALL_PHONE permission granted on real phone |
| `send_whatsapp` | WhatsApp installed |
| `toggle_dnd` | ACCESS_NOTIFICATION_POLICY granted (Settings screen) |
| `quick_settings` brightness | WRITE_SETTINGS granted (Settings screen) |
| WhatsApp auto-send | Real device + Accessibility Service enabled in Settings |
| `navigate_to` | Google Maps installed |
| `media_control` | Media actively playing on device |
