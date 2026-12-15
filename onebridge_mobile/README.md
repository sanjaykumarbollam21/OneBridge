# OneBridge Mobile — Android Client (Flutter)

The Android client for OneBridge. A Flutter app with Kotlin native integration, featuring a warm editorial design system, guided onboarding, voice capture, telephony skills, notification mirroring, and bidirectional Hub communication over LAN WebSocket.

---

## Features

- **Warm & Dark Modes** — Warm Espresso/Caramel/Sand light theme plus pure black-and-white monochrome dark mode with static/rotating particle orb in `VoiceModeScreen`
- **Dedicated Voice Mode & Continuity Dashboard** — Full-screen `VoiceModeScreen` triggered from center mic or wake phrase, keeping Home focused on quick actions & continuity
- **QR Camera Pairing Scanner** — Dedicated `PairingScannerScreen` with 6-character code fallback
- **TTS** — Native Android TextToSpeech with fallback to Hub Piper TTS
- **Phone Skills** — `make_call` (`ACTION_CALL` with `ACTION_DIAL` emergency guard), `send_whatsapp` (`wa.me` pre-filled compose → `opened_ui` `"Message is ready, tap send."`), `send_sms`, `get_battery` (live battery/charging/Wi-Fi telemetry), dynamic `PackageManager` `open_app`, `open_website`
- **System Skills** — `set_timer` (AlarmClock), `toggle_dnd` (NotificationManager), `quick_settings` (brightness direct with `WRITE_SETTINGS`, WiFi/BT/data/airplane via Settings panel `opened_ui`), `media_control` (AudioManager key dispatch), `add_calendar_event` (CalendarContract), `navigate_to` (Google Maps intent)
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
│   ├── main.dart                        # App entry point, router, continuity dashboard
│   ├── clipboard/                       # Clipboard sync action
│   ├── files/                           # Scoped-storage index, transfer client, send files UI
│   ├── handover/                        # Session handover client
│   ├── l10n/                            # Localization (English / Hindi)
│   ├── screens/                         # onboarding_screen, pairing_scanner_screen, voice_mode_screen
│   ├── services/                        # native_bridge.dart (MethodChannel/EventChannel bridge)
│   ├── settings/                        # app_permissions_screen, personalization_screen
│   ├── theme/                           # Light warm & monochrome dark theme tokens
│   ├── voice/                           # audio_capture, tts_player, voice_client, wake_word_service
│   ├── wake/                            # wake_claim_client.dart
│   └── widgets/                         # acoustic_stage, orbs, floating nav bar, pair sheet, confirmation card
├── android/
│   ├── app/src/main/
│   │   ├── kotlin/com/onebridge/assistant/
│   │   │   ├── MainActivity.kt               # Flutter activity, method channel setup
│   │   │   ├── OneBridgeAudioEngine.kt       # AudioRecord / AudioTrack / TextToSpeech
│   │   │   ├── OneBridgeCallTracker.kt       # PhoneStateListener call state tracker
│   │   │   ├── OneBridgeForegroundService.kt # Sticky continuity service
│   │   │   ├── OneBridgeNotificationListener.kt
│   │   │   ├── OneBridgeTelephonyActions.kt  # Native actions (calls, SMS, WhatsApp, openApp, battery/Wi-Fi)
│   │   │   ├── OneBridgeFileUtils.kt
│   │   │   └── BootReceiver.kt               # Restart background service after reboot
│   │   ├── AndroidManifest.xml
│   │   └── res/
│   └── app/src/test/kotlin/com/onebridge/assistant/OneBridgeNativeTest.kt
├── test/
│   └── widget_test.dart                 # 22 Flutter unit & widget tests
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

---

## Skills Requiring a Real Device

The following behaviours can only be verified on physical hardware:

| Skill | Requirement |
|---|---|
| `make_call` ACTION_CALL | CALL_PHONE permission granted on real phone (emergency numbers always use dialer) |
| `send_whatsapp` | WhatsApp installed (opens compose UI pre-filled) |
| `toggle_dnd` | ACCESS_NOTIFICATION_POLICY granted (Settings screen) |
| `quick_settings` brightness | WRITE_SETTINGS granted (Settings screen) |
| `navigate_to` | Google Maps installed |
| `media_control` | Media actively playing on device |
