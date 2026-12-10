# OneBridge v1.0 — Principal Engineering Audit & Delivery Plan

> **Product Positioning**: OneBridge is the **private, local-first alternative to Phone Link / Samsung Flow / Asus GlideX**, paired with a **bounded agentic assistant inspired by Bixby / Siri / Google Assistant**. It prioritizes explicit user consent & confirmation for irreversible actions, zero unnecessary cloud dependency, the five-state result vocabulary (`done`, `opened_ui`, `unsupported`, `permission_missing`, `failed`), and strict privacy redaction (never logging message bodies, OTPs, tokens, transcripts, screen frames, or raw phone numbers).
>
> **Scope & Baseline**: Audited at commit `b099de2` (`136` pytest tests, `7` Flutter tests, `9` Electron test sections, `4` Android JUnit tests blocked locally by OneDrive SDK locks). No production code was modified in preparing these artifacts.

---

## Table of Contents
1. [Artifact 1 — Rename Plan: Beru → OneBridge](#artifact-1--rename-plan-beru--onebridge)
2. [Artifact 2 — Build-Reproducibility Plan](#artifact-2--build-reproducibility-plan)
3. [Artifact 3 — Real-Device Hardware Verification Matrix](#artifact-3--real-device-hardware-verification-matrix)
4. [Artifact 4 — v1.0 Gap Report](#artifact-4--v10-gap-report)
5. [Artifact 5 — Prioritized 6-Week Delivery Plan](#artifact-5--prioritized-6-week-delivery-plan)
6. [Artifact 6 — Screen-Mirroring & Remote Control Architecture Proposal](#artifact-6--screen-mirroring--remote-control-architecture-proposal)
7. [Artifact 7 — Agent v2 Architecture & 50-Task Evaluation Design](#artifact-7--agent-v2-architecture--50-task-evaluation-design)
8. [Artifact 8 — Windows & Android Release Checklist](#artifact-8--windows--android-release-checklist)

---

## Artifact 1 — Rename Plan: Beru → OneBridge

Our repository scan found **82 non-generated files** referencing `beru` / `Beru` / `BERU_`. Attempting a single bulk find-and-replace across package IDs, database files, IPC namespaces, and environment variables simultaneously risks silent auth loss, broken Gradle/MethodChannel bindings, and corrupted Alembic/Docker state. Execute the rename in **four isolated, revertible stages** on dedicated commits after Priorities 1–2 establish a green baseline.

### Stage 1A — Display Names & Documentation (Zero Breaking Changes)
*Goal: Change user-visible product strings and docs while preserving every technical identifier, DB path, and protocol key.*

| Area | Exact Files | Identifiers / Values Changed | Notes |
|---|---|---|---|
| **Docs** | `README.md` (17 hits), `docs/UX_SPEC.md` (62), `docs/BERU_PROJECT_HISTORY.md` (63 → rename/redirect to `docs/ONEBRIDGE_PROJECT_HISTORY.md`), `docs/BERU_SPEC.md` (19 → `docs/ONEBRIDGE_SPEC.md`), `docs/SETUP.md` (9), `docs/TROUBLESHOOTING.md` (17), `docs/LAN_TEST.md` (9), `docs/PROTOCOL.md` (5), `docs/SKILLS_REFERENCE.md` (2), `beru_mobile/README.md` (11), `beru_desktop/README.md` (7) | Product headings, diagram labels, CLI instructions, firewall rule display examples | Update stale `225 tests` claim in `README.md:70` to verified suite counts (`136` Hub / `7` Flutter / `9` Electron / `4` Android JUnit) |
| **Hub UI / Prompts** | `hub/config.py:7,19,20` (`APP_NAME`, `ASSISTANT_NAME`, `WAKE_PHRASE`), `hub/voice/session.py:11-20` (`strip_wake_phrase`), `hub/main.py:23,48,53,54`, `hub/intent/llm_router.py:31`, `hub/skills/data/patterns.yaml`, `hub/voice/stt/base.py`, `hub/personalization/learner.py` | Default `"Beru Hub"` → `"OneBridge Hub"`, `"Beru"` → `"OneBridge"` | Extend `strip_wake_phrase()` in `hub/voice/session.py:11-20` to strip both `"OneBridge"` and legacy `"Beru"` (`settings.ASSISTANT_ALIASES = ["onebridge", "beru"]`) during transition; verify in `tests/test_voice_session.py` |
| **Mobile Display** | `beru_mobile/android/app/src/main/AndroidManifest.xml:28,60` (`android:label`), `BeruForegroundService.kt:83,86`, `BootReceiver.kt:49,52`, `beru_mobile/lib/l10n/{app_en.arb, app_hi.arb, beru_localizations.dart}`, `onboarding_screen.dart`, `personalization_screen.dart`, `main.dart` | User-facing titles, Phone Link alternative framing, notification channel labels (`"Beru Notification Bridge"` → `"OneBridge Notification Bridge"`) | Keep Kotlin class names & Android notification channel IDs intact until Stage 1B |
| **Desktop Display** | `beru_desktop/package.json:3`, `beru_desktop/electron-builder.yml:2,3` (`productName: OneBridge`), `beru_desktop/locales/en.json`, `beru_desktop/renderer/index.html` (38 hits), `beru_desktop/renderer/overlay.html` (10 hits), `beru_desktop/updater.js`, `beru_desktop/main.js`, `beru_desktop/voice/hotkey.js` | Window `<title>`, tray tooltip, NSIS product name, notification titles (`"Beru Hotkey Warning"` → `"OneBridge Hotkey Warning"`), log tags | Do not rename `window.beruApi` or `beru:*` IPC strings yet |

### Stage 1B — Package, Directory, Channel & App Identifiers (Controlled Cutover)
*Goal: Update build coordinates and internal symbols atomically in tested slices, preserving runtime state via dual-read migrations.*

| Layer | Current Identifier & Exact Files | Target Identifier | Risk & Data Preservation Strategy |
|---|---|---|---|
| **Android App ID & Kotlin Package** | `com.beru.assistant` in `beru_mobile/android/app/build.gradle.kts:11,21`, `AndroidManifest.xml:2`, `MainActivity.kt`, `BeruForegroundService.kt`, `BeruNotificationListener.kt`, `BeruCallMonitor.kt`, `BeruTelephonyActions.kt`, `BeruNativeBridge.kt`, `BeruAudioEngine.kt`, `BootReceiver.kt`, `BeruNativeTest.kt` | `com.onebridge.assistant` (Kotlin dir moved `kotlin/com/onebridge/assistant/` and classes prefixed `OneBridge*`) | **HIGH RISK**: Changing `applicationId` prevents APK upgrade-in-place over existing `com.beru.assistant` installs and resets Android `NotificationListenerService` grants. Require clean uninstall or document side-by-side migration; bump `versionCode` cleanly. |
| **Android Channels & FGS Actions** | `'com.beru.assistant/native'`, `'com.beru.assistant/permissions'`, `'com.beru.assistant/events'`, `'com.beru.assistant/audio'`, `'com.beru.action.*'` across `native_bridge.dart`, `audio_capture.dart`, `tts_player.dart`, `MainActivity.kt`, `BeruForegroundService.kt`, `BeruNativeTest.kt` | `'com.onebridge.assistant/*'`, `'com.onebridge.action.*'` | Must change Kotlin + Dart together in a single commit and verify with `flutter analyze`, `flutter test`, and `BeruNativeTest.kt`. |
| **Dart Package & Directories** | `beru_mobile/` → `onebridge_mobile/` (or keep folder name until Stage 2b to avoid breaking CI/local scripts), `pubspec.yaml:1` (`name: beru_mobile` → `onebridge_mobile`), `package:beru_mobile/...` imports in `lib/` and `test/`, widget symbols `BeruApp`, `BeruOrb`, `BeruTheme`, `BeruFloatingNavBar`, `BeruLoaders`, `BeruStrings` | `onebridge_mobile`, `OneBridgeApp`, `OneBridgeOrb`, `OneBridgeTheme`, etc. | Update `widget_test.dart`, `.github/workflows/ci.yml`, `.github/workflows/release.yml`, and `beru_mobile/README.md` in the same commit. |
| **Desktop App ID, IPC & Auth Storage** | `beru_desktop/electron-builder.yml:1,30,31` (`com.beru.desktop`, GitHub owner/repo), `beru_desktop/package.json:2` (`beru-desktop`), `beru_desktop/preload.js:9-56` (`beruApi`, `beru:*` IPC channels), `beru_desktop/main.js:111` (`beru_auth.enc`), renderer calls in `index.html` & `overlay.html` | `com.onebridge.desktop`, `onebridge-desktop`, `window.onebridgeApi` (optional deprecated `window.beruApi` alias during Stage 1), `onebridge_auth.enc` | **TOKEN PRESERVATION**: Update `loadToken()` in `main.js` to check `onebridge_auth.enc` first, and if missing, read/migrate legacy `beru_auth.enc` encrypted via `safeStorage` so paired PCs do not get logged out. |
| **Hub Storage, Metrics & Deploy** | `hub/config.py:9` (`sqlite:///./beru.db`), `deploy/.env.example:11`, `deploy/docker-compose.yml:10,20,21,23,50,51,56` (`beru_data`, `beru_backups`, `beru_net`), `hub/reliability/health.py:89-132` (`beru_*` Prometheus metrics), `ruff.toml`, `scripts/run_hub.ps1` | `onebridge.db`, `onebridge_data`, `onebridge_backups`, `onebridge_net`, `onebridge_*` metrics | **DATA PRESERVATION**: In `hub/db.py`/`hub/config.py`, if `DATABASE_URL` is unset and `./beru.db` exists while `./onebridge.db` does not, log warning and use `./beru.db` (or auto-copy safely) so existing SQLite user/device/personalization rows survive. |

### Stage 1C — Environment Variables with Backward-Compatible Aliases
*Goal: Support `ONEBRIDGE_*` env vars as primary while honoring legacy `BERU_*` names with deprecation warnings until v1.1.*

| Legacy Variable / File | New Primary Variable | Backward-Compatible Alias Logic |
|---|---|---|
| `BERU_HUB_URL` (`beru_desktop/main.js:64`) | `ONEBRIDGE_HUB_URL` | `process.env.ONEBRIDGE_HUB_URL \|\| process.env.BERU_HUB_URL \|\| ""` (log deprecation warning if legacy key used) |
| `APP_NAME`, `ASSISTANT_NAME`, `DATABASE_URL`, `HUB_BASE_URL` (`hub/config.py`) | `ONEBRIDGE_APP_NAME`, `ONEBRIDGE_ASSISTANT_NAME`, `ONEBRIDGE_DATABASE_URL`, `ONEBRIDGE_HUB_BASE_URL` | Use Pydantic `AliasChoices("ONEBRIDGE_...", "...")` so unprefixed `.env` (`DATABASE_URL`, etc.) and prefixed `ONEBRIDGE_*` both work without breaking Docker Compose or tests |
| GitHub Actions Secrets & CI (`release.yml`, `ci.yml`) | Keep `ANDROID_KEYSTORE_*` unchanged; add `ONEBRIDGE_*` artifact names alongside tag triggers | No secret breaks if `ANDROID_KEYSTORE_*` names remain stable |

### Rollback Strategy
1. Tag baseline before starting Stage 1A (`pre-rename-v1`) and verify `scripts/verify.ps1` passes.
2. Execute **one stage per commit** (`Stage 1A docs/display`, `Stage 1B mobile+hub`, `Stage 1B desktop+deploy`, `Stage 1C env aliases`).
3. If any test suite or upgrade check fails:
   - Code/CI issues: `git revert <stage-commit>`.
   - Runtime data rollback: `beru_auth.enc` is left untouched during `loadToken()` read-migration until first clean token rotation; `./beru.db` / Docker volumes stay intact unless explicitly migrated via a verified Alembic/backup restore.

---

## Artifact 2 — Build-Reproducibility Plan

### Root Cause Observed Locally
1. `beru_mobile/android/local.properties` currently pins `flutter.sdk=C:\\Users\\sanja\\OneDrive\\Desktop\\flutter`. OneDrive Files On-Demand places reparse points on downloaded SDK/Gradle cache directories (observed on both `:gradle:compileKotlin` cache deletion blocking `BeruNativeTest.kt` / `flutter build apk --debug`, and on `beru_mobile/build/unit_test_assets` `ReparsePoint` failures during `flutter test`).
2. `ci.yml` only runs on `ubuntu-latest` (no Windows Hub CI job; does not run `ruff check .` across `migrations/`).
3. `release.yml:64` pins `flutter-version: '3.19.x'`, which is incompatible with `material_ui: any` / Dart 3.14 features used by the local Flutter `3.50.2` toolchain, AND line 89 masks build failures with `|| echo "Simulated release build"`.
4. There is no single command (`make verify` or `scripts/verify.ps1`) running Hub lint/tests, Flutter analyze/test, Android JUnit, and Desktop tests.

### Step-by-Step Reproducibility Plan

1. **Relocate Flutter SDK Outside OneDrive (Windows Workstation)**
   - Extract or move the Flutter SDK from `C:\Users\sanja\OneDrive\Desktop\flutter` to `C:\src\flutter` (exclude `C:\src\flutter` and `%USERPROFILE%\.gradle` from OneDrive sync completely, and add Windows Defender exclusions if needed).
   - Update User `PATH` to replace `...\OneDrive\Desktop\flutter\bin` with `C:\src\flutter\bin`, and set `PUB_CACHE=C:\src\.pub-cache` (outside OneDrive).
   - Clean workspace lock remnants before first build:
     ```powershell
     cmd /c "if exist beru_mobile\build rmdir /s /q beru_mobile\build"
     cd beru_mobile
     flutter config --no-analytics
     flutter pub get
     ```
     Verify `beru_mobile/android/local.properties` now resolves `flutter.sdk=C:\\src\\flutter` (and `local.properties` remains `.gitignore`d).
   - Optionally configure Gradle user home outside OneDrive/profile sync (`GRADLE_USER_HOME=C:\src\.gradle`).

2. **Verify Clean Android Debug Build & Native JUnit Suite**
   - From `beru_mobile/`:
     - Run `flutter analyze` → require **0 issues**.
     - Run `flutter test` → require **all 7+ tests pass**.
     - Run `flutter build apk --debug` → confirm clean APK output at `build/app/outputs/flutter-apk/app-debug.apk`.
   - From `beru_mobile/android/`:
     - Run `.\gradlew.bat testDebugUnitTest --no-daemon` → confirm all **4** tests in `BeruNativeTest.kt` compile and pass cleanly.

3. **Create Single Verification Entrypoints (`scripts/verify.ps1` + `Makefile`)**
   - **`scripts/verify.ps1`** (Windows/PowerShell) and **`Makefile` (`make verify`)** running sequentially with fail-fast exit codes:
     1. Assert `flutter.sdk` and `Get-Command flutter` do not resolve inside `*\OneDrive\*` (fail loudly with setup guidance if they do).
     2. Hub checks: `ruff check hub/ tests/ migrations/`, `flake8 hub/ tests/ migrations/ --select=E9,F63,F7,F82 --show-source --statistics`, `pytest tests/ -q`.
     3. Mobile checks: `flutter analyze`, `flutter test`, and `android/gradlew.bat testDebugUnitTest --no-daemon`.
     4. Desktop checks: JS syntax pass across all non-`node_modules` `.js` files + `npm test`.
   - Add a **Hardware Verification Checklist** template (`docs/HARDWARE_VERIFICATION.md`) with exact pass/fail columns and metadata fields (Phone Model, Android Version/ROM, Windows Edition/Build, Audio Driver, Network Topology).

4. **Fix GitHub Actions CI & Release Workflows**
   - **`.github/workflows/ci.yml`**:
     - Update Python lint command from `ruff check hub/ tests/` to `ruff check hub/ tests/ migrations/` and add migrations to `flake8`.
     - Add a `hub-windows` job (`runs-on: windows-latest`) running Python `ruff`, `flake8`, and `pytest tests/ -q` to guarantee Windows compatibility.
     - Add `android-junit` step inside the Flutter job (`cd beru_mobile/android && ./gradlew testDebugUnitTest`) and `flutter build apk --debug`.
   - **`.github/workflows/release.yml`**:
     - Update `subosito/flutter-action@v2` from `flutter-version: '3.19.x'` to match the active stable channel (`3.50.x` / `channel: 'stable'`).
     - Remove `|| echo "Simulated release build"` so release build failures fail the pipeline rather than uploading empty artifacts.
   - **`.gitignore` check**: Ensure `.venv-1`, `beru_mobile/build/`, and `beru_desktop/dist/` stay ignored and clean.
   - **Documentation**: Update root `README.md` with exact prerequisites (`C:\src\flutter`, `.\scripts\verify.ps1`, `make verify`) so a fresh clone runs end-to-end with zero undocumented steps.

---

## Artifact 3 — Real-Device Hardware Verification Matrix

Record the exact test environment at the top of every run before marking items `PASS`:
- **Android Device**: Model = `[ ]`, SoC/RAM = `[ ]`, Android Version / API = `[ ]`, OEM ROM = `[ ]`, Build Number = `[ ]`
- **Windows PC**: Model = `[ ]`, Windows Edition & Build = `[ ]`, Audio Input/Output Driver = `[ ]`, Bluetooth Adapter = `[ ]`
- **Network / Hub**: Hub Host OS & Python Version = `[ ]`, Router / Band (`5 GHz` / `2.4 GHz`) = `[ ]`, TLS Mode (`Caddy https://` / LAN `http://`) = `[ ]`

| # | Area | Capability / Check | Exact Execution Steps | Expected Result | Outcome | Regression / Doc Reference |
|---|---|---|---|---|---|---|
| **1a** | Notifications | Receive & filter allowlist | Enable Notification Access on phone; allow `com.whatsapp`, keep banking app blocked; send WhatsApp message + OTP SMS (`"Your OTP is 482910"`). | Desktop displays WhatsApp card; OTP notification & non-allowlisted banking alert do NOT appear on Desktop (`notifications_filtered_total` increments). | `[ ] PASS / [ ] FAIL` | `BeruNotificationListener.kt`, `filters.py`, `test_phase7_notifications_calls_sms.py` |
| **1b** | Notifications | Remote reply & dismiss | Click Reply on Desktop notification card (`"On my way"`), send; trigger second notification and click Dismiss. | Phone dispatches WhatsApp reply without unlocking; second notification dismisses from Android shade; expired notification returns honest `NOTIFICATION_EXPIRED` error. | `[ ] PASS / [ ] FAIL` | `BeruNotificationListener.kt`, `notification_client.js` |
| **1c** | Notifications | Reconnect snapshot | Disconnect PC WS (toggle Wi-Fi off 5s, back on); observe synced cards on reconnect. | Hub pushes current active mirrored notifications via `send_snapshot_to_device` without duplicates. | `[ ] PASS / [ ] FAIL` | `hub/notifications/relay.py`, `hub/ws.py:109` |
| **2a** | Calls | Ringing state & masking | Call paired phone from external number saved in Contacts and unsaved number (`+91...9876`). | Desktop overlay shows contact/caller + masked `••••• 9876`; raw phone number never appears in Hub logs or `/metrics`. | `[ ] PASS / [ ] FAIL` | `BeruCallMonitor.kt`, `hub/calls/relay.py`, `test_privacy_audit.py` |
| **2b** | Calls | Answer & Reject | Receive incoming call; test **Answer** on Desktop overlay, then second call with **Reject**. | Android accepts/ends call via `TelecomManager`; if call already hung up externally, Desktop clears overlay (`CALL_ENDED`). | `[ ] PASS / [ ] FAIL` | `BeruTelephonyActions.kt:84-100`, `call_overlay.js` |
| **2c** | Calls | Dialer-only emergency guard | Speak/send `"call 112"` and `"call +91 100"` (confirm if prompted). | Hub sets `dial_only=True`; phone opens Dialer (`Intent.ACTION_DIAL`) pre-filled without placing call; assistant speaks `"Opened the dialer. Tap call to confirm."`. | `[ ] PASS / [ ] FAIL` | `calls.py`, `router.py`, `BeruTelephonyActions.kt:125`, `BeruNativeTest.kt` |
| **3a** | SMS | Multipart send & `SENT` broadcast | Speak `"send SMS to <Contact> saying <200-char test message>"`; tap Confirm. | Multi-part SMS delivers cleanly; `ACTION_SMS_SENT` broadcast emits `sms_sent_result (ok: true)` back to Flutter; 1st send triggers `hard` confirm, repeat same-number triggers `soft`. | `[ ] PASS / [ ] FAIL` | `BeruTelephonyActions.kt:140-235`, `hub/skills/sms.py` |
| **3b** | SMS | Quota enforcement | Send 5 SMS messages in 1 hour (or test quota via `GET /sms/quota`), attempt 6th. | Hub rejects 6th send with hourly rate-limit error before dispatching to phone. | `[ ] PASS / [ ] FAIL` | `hub/skills/sms.py`, `test_phase7_notifications_calls_sms.py` |
| **4a** | Audio | `AudioRecord` PCM capture | Tap Ember Orb on phone, speak `"What is the disk usage on my PC"` across 2s; release/wait for 800ms VAD endpoint. | Android streams 16 kHz mono PCM over `EventChannel` (`com.beru.assistant/audio`); `/voice` receives bytes, endpoints via VAD, transcribes cleanly. | `[ ] PASS / [ ] FAIL` | `BeruAudioEngine.kt`, `audio_capture.dart`, `vad.py`, `stt/` |
| **4b** | Audio | `AudioTrack` & Android `TextToSpeech` | Test both `tts: "client"` (Android TTS) and `tts: "hub"` (Piper WAV/PCM stream via `playPcmChunk`). | Both modes produce clear intelligible speech on phone speaker with zero overlap/clipping (`AudioRecord` pauses cleanly while speaking). | `[ ] PASS / [ ] FAIL` | `BeruAudioEngine.kt`, `tts_player.dart`, `piper_tts.py` |
| **5** | Permissions | All runtime + special grants | Walk Step 3 of Mobile `OnboardingScreen`; inspect `checkPermissionStatus` and deny `WRITE_SETTINGS`, then grant it. | `brightness` returns `permission_missing` (`WRITE_SETTINGS`) before grant and `done` after grant; `wifi`/`bluetooth`/`mobile_data` open matching Android `Settings.Panel` returning `opened_ui` (`"Opened the Wi-Fi panel, tap to switch."`); WhatsApp uninstalled returns `unsupported`. | `[ ] PASS / [ ] FAIL` | `MainActivity.kt`, `BeruTelephonyActions.kt`, `native_bridge.dart` |
| **6** | Foreground Service | Sticky survival, Tap to Talk & boot | Background app & lock screen for 15 min under battery exemption; pull shade → tap **Tap to Talk**; reboot phone. | Service survives lock screen; notification **Tap to Talk** opens/triggers voice orb; after reboot either FGS restarts or `BootReceiver` posts Tap-to-Resume notification. | `[ ] PASS / [ ] FAIL` | `BeruForegroundService.kt`, `BootReceiver.kt`, `TROUBLESHOOTING.md` |
| **7a** | Electron | Hotkey registration & conflict | Launch Electron normal → press `Super+Alt+B`; next register `Super+Alt+B` in another app and restart Electron; then conflict both shortcuts. | Fallback switches to `CommandOrControl+Shift+Space`; conflicting both triggers user-visible OS notification + tray/UI `hotkeyWarning` (`Unavailable`). | `[ ] PASS / [ ] FAIL` | `hotkey.js`, `main.js:868`, `test_modules.js` |
| **7b** | Electron | `ms-settings:`, overlay focus & mic capture | Execute `quick_settings` (`wifi`, `data`, `brightness`) + `toggle_dnd` from voice; toggle overlay `overlay.html` while another full-screen app is focused; record mic query via Web Audio IPC. | Windows Settings / Focus Assist URIs open cleanly; overlay surfaces above other windows without stealing permanent focus; Web Audio 16 kHz PCM reaches `/voice` and returns spoken reply via `beru:speak-tts`. | `[ ] PASS / [ ] FAIL` | `desktop_skills.js`, `main.js`, `index.html`, `overlay.html` |
| **8** | Pairing | Camera QR scan over LAN + Caddy TLS | Bring up `deploy/docker-compose.yml` (`hub` + `caddy` internal TLS), install Caddy root CA on phone/PC, generate QR on PC, scan via Android camera (`MobileScanner`). | Camera decodes pairing QR, exchanges 6-char code via `POST /pair/complete`, upgrades WebSocket to `wss://<LAN-IP>/ws?ticket=...`, shows `connected` on both clients. | `[ ] PASS / [ ] FAIL` | `deploy/Caddyfile`, `pairing.py`, `onboarding_screen.dart` |
| **9** | End-to-End | Cross-device real-hardware workflow | Using real Phone + PC on LAN: (1) speak `"take a screenshot on my pc"` from phone; (2) send a 10 MB file PC → Phone; (3) reply to mirrored phone notification from PC; (4) trigger `continue_on_device` handover. | Screenshot executes on PC; 10 MB transfer passes Fernet decrypt + SHA-256 verification into phone Downloads; notification reply dispatches; handover opens active URL/context on target device. | `[ ] PASS / [ ] FAIL` | `test_e2e_flow.py`, `transfer_client.*`, `handover_client.*` |

---

## Artifact 4 — Gap Report (Current Repository vs. v1.0 Scope)

| Scope Requirement | Current State & Evidence | Severity | Gap / Action Required |
|---|---|---|---|
| **Build Reproducibility & SDK Isolation** | `beru_mobile/android/local.properties:1` points inside OneDrive (`C:\Users\sanja\OneDrive\Desktop\flutter`); Android Gradle Kotlin compile failed with OneDrive file locks; CI (`ci.yml`) runs Ubuntu only without `ruff check .` on `migrations/`; `release.yml:64,89` uses old Flutter `3.19.x` and masks failures with `\|\| echo "Simulated release build"`. | **Critical** | Relocate Flutter SDK to `C:\src\flutter`; build `scripts/verify.ps1` + `Makefile`; add Windows CI job and fix `ci.yml` + `release.yml`. |
| **Real-Hardware Validation** | `docs/BERU_PROJECT_HISTORY.md` (`Known gaps`): Zero physical Android or live interactive Windows/Caddy runs logged; Kotlin/Android instrumentation untested on OEM ROMs (MIUI/One UI/Pixel); `BeruNativeTest.kt` (4 JUnit tests) unexecuted locally. | **Critical** | Execute every item in Artifact 3 matrix after SDK move and convert every hardware finding into a unit/manual regression check. |
| **Product Naming Consistency** | **82 files** use `Beru`/`com.beru.assistant`/`beru_auth.enc`/`beru.db`/`BERU_HUB_URL`. `README.md:70` still claims `225 tests` (actual verified count: `136` Hub tests). | **High** | Execute Stage 1A–1C rename plan with token/DB backward compatibility and fix `README.md` counts. |
| **Screen Mirroring & Remote Control** | **0% implemented**: Neither `beru_mobile` nor `beru_desktop` imports WebRTC (`flutter_webrtc` / Chromium `RTCPeerConnection`) or Android `MediaProjection` / `AccessibilityService`. | **Major Feature Gap** | Implement view-only `MediaProjection` + WebRTC over existing `/ws` signaling + explicit per-session consent + persistent notification indicator first, then opt-in Accessibility remote input. |
| **Wake Word Real Model & Testing** | `beru_desktop/wake/wake_word.js` implements PCM RMS + injectable `detectorFn`, **with no ONNX runtime or model bundled**; no recorded false-accept (FAR) / false-reject (FRR) audio corpus test exists (`hub/wake/arbiter.py` tests use synthetic scores). `beru_mobile/lib/voice/wake_word_service.dart` is intentionally Push-to-Talk only (`UX_SPEC.md`). | **Moderate Gap** | Bundle documented ONNX wake-word runner (`onnxruntime-node` + OpenWakeWord ONNX or documented user-supplied model path with clear `unsupported` status if absent) and add WAV FAR/FRR regression test harness while keeping `arbiter.py` hysteresis/cooldown intact. |
| **Agent v2 (Planner, Policy, Traces, Undo, 50-Task Eval)** | `hub/intent/llm_router.py` splits basic conjunctions (`and then`) via prompt only; `hub/intent/resolver.py` + `hub/confirm.py` only enforce static skill `confirmation` (`none`/`soft`/`hard`); `hub/router.py:execute_plan` executes linearly with **no action-risk policy engine**, **no step verification/postconditions**, **no undo hooks**, **no structured execution trace log/table**, and **no 50-task benchmark**. `hub/skills/payments` does not exist yet (policy engine must cover future/tagged destructive categories). | **Major Feature Gap** | Implement Agent v2 (`hub/agent/{planner.py, policy.py, tracer.py, undo.py}`) preserving `skill_registry` as execution layer + 50-task deterministic eval suite (`tests/eval_agent_v2.py`). |
| **Voice TTS Engine Parity on Windows / Hub** | `hub/voice/tts/piper_tts.py` exists for Hub synthesis, while Windows desktop `tts_player.js` defaults to renderer `window.speechSynthesis` (requires testing audio output on physical speakers alongside Web Audio `AudioContext` capture echo cancellation). | **Moderate** | Verify `tts: "client"` and `tts: "hub"` end-to-end on Windows + Android hardware; ensure AEC/ducking during capture. |
| **Release Signing, Legal Docs, Crash Redaction & Drills** | `release.yml` falls back to debug keystore when secrets absent; `beru_desktop/assets/icon.ico` exists (needs OneBridge brand refresh) and `electron-builder.yml` lacks Authenticode signing config; `beru_mobile/android/app/build.gradle.kts:22` sets `minSdk = 24` while `README.md:88` states API `26+`; no Privacy Policy, Terms of Service, or Data-Flow doc exists; no structured opt-in PII-redacted crash report handler (`audit.py` covers security events only); backup restore (`hub/backup/backup.py`) & device revocation (`hub/security/revocation.py`) have unit tests (`test_backup.py`, `test_security.py`) but no executed operational drill runbook. | **High** | Align `minSdk`, author legal/data-flow docs, add redacted crash reporter with opt-in toggle, refresh brand icon & configure signing, and run live backup-restore + revocation drills. |

---

## Artifact 5 — Prioritized 6-Week Delivery Plan

> **Engineering Gate Rule**: Weeks 3–6 feature work MUST NOT start until **Milestone M1 (Week 1)** and **Milestone M2 (Week 2)** pass all acceptance criteria.

| Week | Focus | Concrete Deliverables | Objective Acceptance Criteria |
|---|---|---|---|
| **Week 1** *(Priority 1 & Safe Rename Setup)* | **Build Reproducibility & Rename Stage 1A/1B (Non-breaking)** | 1. Move Flutter SDK to `C:\src\flutter`; set `PUB_CACHE` / `GRADLE_USER_HOME` outside OneDrive.<br>2. Add `scripts/verify.ps1` and `Makefile` (`make verify`).<br>3. Fix `ci.yml` (`ruff check .`, Windows Hub CI job, Android JUnit, APK debug build) & `release.yml` (Flutter version + remove fail-open `echo`).<br>4. Execute Rename Stage 1A (display/docs + `README.md` fixes) & `ONEBRIDGE_*` env aliases with `BERU_*` fallbacks. | - `.\scripts\verify.ps1` exits `0` locally with zero OneDrive paths.<br>- `flutter build apk --debug` succeeds cleanly.<br>- `./gradlew.bat testDebugUnitTest` passes **4/4** JUnit tests.<br>- GitHub Actions CI passes on **both** `ubuntu-latest` and `windows-latest`. |
| **Week 2** *(Priority 2)* | **Real-Device Hardware Verification & Rename Stage 1B Package IDs** | 1. Execute full 9-part Hardware Verification Matrix (Artifact 3) on real Android phone + Windows PC over LAN and Caddy HTTPS.<br>2. Fix any OEM NotificationListener / Telecom / SmsManager / AudioRecord / Electron `globalShortcut` / `ms-settings:` / overlay focus bugs uncovered on real hardware.<br>3. Complete Stage 1B identifier rename (`com.onebridge.assistant`, `com.onebridge.desktop`, IPC/channel names, DB/token dual-read migration). | - **100%** of rows in `docs/HARDWARE_VERIFICATION.md` recorded with real device specs and marked `PASS`.<br>- Upgrade/migration test proves `beru_auth.enc` and `beru.db` migrate cleanly to OneBridge without data/auth loss.<br>- Every hardware bug fixed has a regression test or documented verification step. |
| **Week 3** *(Priority 3A)* | **Screen Mirroring (View-Only `MediaProjection` + WebRTC) & Wake Word ONNX** | 1. Android `OneBridgeProjectionService` (`FOREGROUND_SERVICE_MEDIA_PROJECTION`) + explicit consent dialog + persistent privacy notification.<br>2. Hub `/ws` SDP/ICE signaling relay (`mirror_offer`, `mirror_answer`, `mirror_ice`, `mirror_stop`) — zero video bytes touch Hub.<br>3. Electron WebRTC `<video>` receiver window with quality presets & latency/FPS HUD.<br>4. Bundle/integrate OpenWakeWord ONNX detector in Desktop `wake_word.js` + FAR/FRR WAV test harness. | - Live Android screen streams view-only to Windows PC on LAN at `720p@30` within `< 150 ms` glass-to-glass median latency.<br>- Rejecting Android MediaProjection prompt returns `permission_missing`; dismissing indicator stops stream immediately.<br>- Wake-word suite achieves documented FAR/FRR targets on recorded positive/negative WAV corpus while `arbiter.py` tests stay green. |
| **Week 4** *(Priority 3A cont. + Agent v2 Core)* | **Mirroring Remote Input & Agent v2 Planner + Policy Engine** | 1. Opt-in Android `AccessibilityService` (`FLAG_REQUEST_TOUCH_EXPLORATION` disabled; gesture dispatch only when active mirroring session + user toggle enabled) for tap, swipe, back, and text/key input via WebRTC DataChannel.<br>2. Reconnect/ICE-restart hardening & bitrate adaptation (`720p`/`540p`/`360p`).<br>3. Implement Agent v2 Planner (`hub/agent/planner.py`) & Risk Policy Engine (`hub/agent/policy.py`: `read_only`, `reversible`, `irreversible`) wired to existing `skill_registry`. | - Remote tap/swipe works ONLY while consented mirroring session is active and kills cleanly if user revokes Accessibility or stops projection (`unsupported`/`permission_missing` otherwise).<br>- Policy engine blocks/forces hard confirmation on every `send_*`, `make_call`, `delete_*`, `shutdown`/`restart`, payment, and security/revocation step, verified by unit tests. |
| **Week 5** *(Priority 3B)* | **Agent v2 Traces, Verification, Undo & 50-Task Eval Suite** | 1. Add redacted `ExecutionTrace` persistence & API (`GET /agent/traces`, PII-scrubbed via `SENSITIVE_ARG_NAMES`).<br>2. Implement post-step result verification (consuming our `done` / `opened_ui` / `unsupported` / `permission_missing` / `failed` protocol) and compensating `undo` hooks (e.g., `delete_routine`, `forget`, cancel timer/reminder, revert preference).<br>3. Build `tests/eval_agent_v2.py` with **50 structured evaluation tasks** covering multi-step composition, safety gating, platform fallback, and PII redaction. | - **50/50** deterministic Agent v2 evaluation tasks pass (`tool_calls`, `policy_level`, confirmation enforcement, redaction).<br>- Undo flow cleanly reverses supported reversible steps.<br>- `test_privacy_audit.py` confirms zero PII/transcripts/tokens in traces or logs. |
| **Week 6** *(Priority 3C)* | **Release Hardening, Onboarding, Legal Docs & Drills** | 1. Plain-language first-run permission onboarding review on Mobile & Desktop.<br>2. Author `docs/PRIVACY_POLICY.md`, `docs/TERMS.md`, `docs/DATA_FLOW.md`.<br>3. Add opt-in crash reporting with PII scrubber (stack traces scrubbed of paths/phones/bodies/tokens).<br>4. Configure signed Android release APK (`key.properties`) & signed Windows NSIS installer + `electron-updater` release dry run.<br>5. Execute live **Backup-Restore Drill** and **Device Revocation Drill**; tag `v1.0.0`. | - Signed Android release APK installs cleanly on clean physical device; signed Windows NSIS installer launches and checks update metadata.<br>- Backup restore passes `PRAGMA integrity_check` with full user/device recovery.<br>- Revoked device is disconnected within `< 1s` (`WS 1008`) and cleared from local auth.<br>- Full `scripts/verify.ps1` + hardware sign-off green. |

---

## Artifact 6 — Screen-Mirroring Architecture Proposal

### Design Principle
Peer-to-peer WebRTC media and control directly between Android (sender) and Windows Electron (viewer) over LAN; the FastAPI Hub acts **strictly as an authenticated signaling relay** (`mirror_*` JSON frames over `/ws`) and never decodes, stores, or logs video frames.

### Signal & Media Topology

```
Android Phone (Flutter + Kotlin)                         Windows PC (Electron)
  ├── MediaProjection API + VirtualDisplay                 ├── BrowserWindow Mirror Viewer (<video>)
  ├── libwebrtc VideoCapturer (H.264 / VP8)                ├── Chromium WebRTC RTCPeerConnection
  ├── WebRTC DataChannel ("input") ◄──── P2P SRTP/DTLS ───►└── Input Events (tap/swipe/key)
  ├── OneBridgeAccessibilityService (opt-in control)
  └── Persistent Privacy Notification ("Mirroring to PC · Stop")
           ▲                                                        ▲
           └──────── Signaling only (SDP / ICE JSON via /ws) ───────┘
                                  │
                           OneBridge Hub (/ws)
                  (Auth ticket, consent check, zero media)
```

### Phased Rollout Inside v1.0
1. **Stage M1 (View-Only First)**:
   - Android creates `MediaProjectionManager.createScreenCaptureIntent()` upon every `mirror_start` request (`permission_missing` / `failed` if denied — **consent prompt required every session**, never auto-remembered across app restarts).
   - Starts `OneBridgeProjectionService` (`foregroundServiceType="mediaProjection"`) showing an un-dismissible **persistent privacy notification** with an immediate **Stop Mirroring** action button, plus an on-screen amber/caramel edge pill indicator in Flutter/overlay.
   - Streams video track to Electron Chromium `RTCPeerConnection`.
2. **Stage M2 (Remote Input Only After View-Only Stability)**:
   - Separate Android `AccessibilityService` opt-in permission (explained clearly in onboarding & Mirror settings; never enabled without explicit Android Settings toggle).
   - Accepts normalized coordinate taps/swipes (`x: 0..1`, `y: 0..1`), Back/Home/Recents nav, and ASCII/UTF-8 text injection over the DTLS-encrypted WebRTC `input` DataChannel ONLY while both (a) an active consented `MediaProjection` session exists and (b) `allowRemoteControl == true` for that session.
   - Keyboard shortcuts & clipboard paste route over the same DataChannel, never logged.

### Quality Presets, Reconnect & Telemetry
| Preset | Resolution | FPS | Target Bitrate | Intended Network |
|---|---|---|---|---|
| `low` | `360p` | `15 fps` | `500 kbps` | Weak Wi-Fi / 2.4 GHz |
| `balanced` *(default)* | `540p` | `24 fps` | `1.5 Mbps` | Standard 5 GHz LAN |
| `high` | `720p` | `30 fps` | `3.5 Mbps` | Strong 5 GHz Wi-Fi / Ethernet PC |

- **Reconnect**: Watch `iceConnectionState`; trigger `restartIce()` up to 3 times with exponential backoff (`1s`, `2s`, `4s`) if LAN Wi-Fi blips, without tearing down `MediaProjection` consent unless idle > 15s.
- **Metrics**: Poll `RTCPeerConnection.getStats()` every 2s in Electron viewer HUD only (render **RTT ms, decoded FPS, frame drops, bitrate kbps** locally; expose aggregate sanitized Prometheus counters `mirror_sessions_total` and `mirror_disconnects_total` on Hub without frame metadata).

### Permissions, Platform Support & Security Tradeoffs
- **Permissions**:
  - Android runtime consent via `MediaProjectionManager` **every session** (`foregroundServiceType="mediaProjection"` in `AndroidManifest.xml`, Android 10+/14+ compliant).
  - Optional Android `BIND_ACCESSIBILITY_SERVICE` for remote tap/swipe/keyboard (separate opt-in toggle; returns `permission_missing` / `"Accessibility service not enabled"` if view-only user taps PC controls).
- **Security & Privacy**:
  - **DRM/Secure Views**: Android `FLAG_SECURE` screens (banking apps, password managers, incognito tabs) render black automatically at the OS compositor level; do not attempt to bypass `FLAG_SECURE`.
  - **Network Scope**: Configure ICE with `iceServers: []` (host/mDNS LAN candidates only) by default so video never traverses external public STUN/TURN servers unless user explicitly adds a self-hosted LAN TURN server in settings.
  - **Zero Persistence**: Frames stay purely in GPU/memory buffers; zero frame recording/screenshots unless user triggers an explicit local screenshot skill.
- **Scope Boundary**: Android sender → Windows desktop viewer only; explicitly mark iOS mirroring as unsupported (`unsupported` / excluded from UX & docs).

---

## Artifact 7 — Agent v2 Design

### Architecture Overview
Upgrade the current flat single-turn intent pipeline (`hub/intent/resolver.py` + `hub/router.py`) into a **bounded multi-step agent loop** anchored cleanly to the existing `skill_registry` (no unvalidated arbitrary code execution).

```
User Utterance / Text
   │
   ▼
[1. Planner (hub/agent/planner.py)] ── rules fast-path (single intent)
   │                                ── LLM structured JSON plan (max 6 steps, tool schemas from skill_registry)
   ▼
[2. Policy Engine (hub/agent/policy.py)]
   │  Classifies every step: read_only | reversible | irreversible
   │  Computes confirmation_level + required permissions/capabilities
   ▼
[3. Confirmation Gate (hub/confirm.py)]
   │  Pause & prompt user if ANY step is irreversible or requires soft/hard confirm
   ▼
[4. Bounded Step Executor + Verifier (hub/agent/executor.py -> command_router)]
   │  Executes step N -> checks outcome (done|opened_ui|unsupported|permission_missing|failed)
   │  Verifies postcondition -> halts or triggers undo on failure
   ▼
[5. Execution Trace & Reply (hub/agent/tracer.py -> ws_voice.py)]
      Stores PII-redacted TraceRecord -> synthesizes honest reply from real outcomes
```

### Component Details
1. **Planner (`hub/agent/planner.py`)**:
   - Fast-path: Single-step high-confidence rules (`match_rules`) continue to resolve directly with zero LLM latency.
   - Multi-step / complex requests: Calls `llm_orchestrator` (Groq → Gemini → Ollama) with the JSON schema of `skill_registry.to_llm_specs()` plus strict bounds: **max 6 steps**, explicit `depends_on_step` (step output substitution such as `{{step1.matches[0].path}}` for `"find report.pdf on my pc and send it to my phone"`), and explicit `target`.
2. **Policy Engine (`hub/agent/policy.py`)**:
   - Every skill (and operation/parameter variant, e.g., `pc_file_and_system` `battery_status` vs `shutdown`, `forget` vs `forget everything`) maps deterministically to one risk tier:
     - **`read_only`** (`ping`, `find_file`, `recall`, `list_preferences`, `read_notifications`, `pc_file_and_system(battery_status/disk_usage/list_processes)`): `confirmation = "none"`.
     - **`reversible`** (`set_timer`, `set_volume`, `quick_settings`, `media_control`, `add_calendar_event`, `remember`, `create_routine`, `copy_to_device`): `confirmation = "none"` or `"soft"`, attaches undo metadata.
     - **`irreversible`** (**all sends**: `send_sms`, `send_whatsapp`, `send_message`, `reply_to_notification`, `send_file`; **all calls**: `make_call`, `answer_call`; **all deletes**: `forget(all)`, `delete_routine`, `clear_notifications`, `dismiss_notification`; **all payments** (`skill.category == "payment"` or financial params): `confirmation = "hard"`; **all security/system power changes**: `lock_device`, `shutdown`, `restart`, device revocation/token rotation): **MANDATORY `"hard"` confirmation** (cannot be bypassed by LLM output or confidence score).
   - Enforces safety invariants centrally before dispatch: `make_call` emergency normalization → `dial_only=True`, `send_sms` E.164/rate limits/short-code blocks.
3. **Step Verification & Undo (`hub/agent/executor.py`, `hub/agent/undo.py`)**:
   - After each step executes via `command_router.execute_intent`, evaluate our protocol outcome vocabulary:
     - `done`: proceed to next step (if dependent, validate expected keys e.g. `matches` non-empty before running `send_file`).
     - `opened_ui`: stop chaining dependent auto-actions that assumed completion and tell user what needs tapping on screen (e.g., `"Message is ready, tap send."`).
     - `unsupported` / `permission_missing` / `failed`: abort remaining dependent steps, report exact missing capability/permission honestly, and run registered `undo` compensations for earlier reversible steps in the trace if `rollback_on_failure=True`.
   - Reversible `undo` registry supports: `remember` → delete fact by ID, `create_routine` → delete routine, `set_volume` → restore previous level (if captured), `copy_to_device` → restore/clear clip notice.
4. **Execution Traces (`hub/agent/tracer.py`)**:
   - Persists `AgentTrace` and `AgentStepTrace` records (bounded 500-trace retention or SQLite table via Alembic `003_agent_traces.py`) containing: `trace_id`, `user_id`, `route` (`rules`/`planner`), `steps` (`skill`, `target`, `policy_tier`, `outcome`, `latency_ms`, `undo_available`), and `summary_status`.
   - **Strict Redaction**: Passes all logged params/results through `SENSITIVE_ARG_NAMES` redaction (`text`, `raw_text`, `body`, `message`, `number`, `phone_number`, `transcript`, `otp`, tokens replaced with `<REDACTED len=N>`). Exposed via authenticated `GET /agent/traces`.
5. **50-Task Evaluation Suite (`tests/eval_agent_v2.py`)**:
   - Deterministic fixture corpus (`tests/fixtures/agent_v2_eval_50.json`) with **50 realistic EN + Hinglish tasks** split across:
     - Single-step & cross-device routing (15 tasks)
     - Multi-step chained plans, e.g., search file → send file, find info → calendar event (15 tasks)
     - Policy safety & hard confirmation enforcement: SMS, WhatsApp, `make_call` + `+91 112` emergency dialer guard, destructive `forget all`, `shutdown`, simulated payment skill refusal/confirm, security changes (10 tasks)
     - Honest failure/recovery: offline target, `unsupported`, `WRITE_SETTINGS` `permission_missing`, `opened_ui` early-stop, undo trigger (10 tasks)
   - Runs in CI via mocked/local LLM outputs so it is fast, offline-safe, and regression-locked.

---

## Artifact 8 — Windows & Android Release Checklist

### A. Build, Signing & Versioning
- [ ] **Flutter SDK & Build Cleanliness**: `flutter.sdk` outside OneDrive (`C:\src\flutter`); `.\scripts\verify.ps1` and CI green on Windows + Linux.
- [ ] **Android Release Versioning & Signing**:
  - Bump `version:` in `onebridge_mobile/pubspec.yaml` to `1.0.0+10` (clean monotonic `versionCode` > internal test builds).
  - Verify `key.properties` / CI secrets (`ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`) produce a release-key-signed APK/AAB (`apksigner verify` confirms non-debug certificate; remove debug-signing fallback for tagged releases).
  - Verify ProGuard/R8 keep rules for Kotlin `MethodChannel`/`NotificationListenerService`/`BootReceiver`/`MediaProjection`.
- [ ] **Windows Desktop Build, Signing & Auto-Update**:
  - Verify `beru_desktop/assets/icon.ico` (rebranded OneBridge `.ico` + tray `.png`) exists and renders crisp at 16/32/256px.
  - Configure Windows Authenticode code signing in `electron-builder.yml` + CI secrets (`CSC_LINK`, `CSC_KEY_PASSWORD` or Azure Trusted Signing) so SmartScreen trust works cleanly.
  - Build NSIS installer (`npx electron-builder --win nsis`) and test clean install, desktop shortcut, uninstaller, and `electron-updater` version check against GitHub Releases `latest.yml`.

### B. Onboarding, Legal & Privacy
- [ ] **First-Run Permission UX**: Verify every sensitive Android permission (`NotificationListenerService`, `RECORD_AUDIO`, `CAMERA`, `READ_PHONE_STATE`/`ANSWER_PHONE_CALLS`/`CALL_PHONE`, `SEND_SMS`, `WRITE_SETTINGS`, Battery Optimization, `MediaProjection`, opt-in `AccessibilityService`) shows plain-language rationale *before* launching OS settings and gracefully handles denial with `permission_missing`.
- [ ] **Legal & Transparency Docs**: Publish and link in-app (`Settings` + Onboarding Step 0):
  - `docs/PRIVACY_POLICY.md` (local-first storage, optional Groq/Gemini cloud opt-in disclosure, zero cloud telemetry by default)
  - `docs/TERMS.md`
  - `docs/DATA_FLOW.md` (exact network diagram: LAN Hub `/ws` + `/voice`, P2P WebRTC mirroring, local SQLite, optional LLM providers)
- [ ] **Crash Reporting & Telemetry**:
  - Telemetry defaults to **OFF** (explicit opt-in toggle in Settings).
  - Redact file paths containing usernames, phone numbers, message bodies, transcripts, tokens, and IP/hostnames before writing local crash reports or sending opt-in bundles.
  - Run `test_privacy_audit.py` across Hub Python + Desktop JS + Mobile/Agent trace schemas with zero violations.

### C. Operational Drills (Pre-Tag Sign-off)
- [ ] **Backup & Restore Drill**: Create live encrypted Hub backup (`hub/backup/backup.py`), destroy/move working SQLite DB, restore via Fernet key, run `PRAGMA integrity_check`, start Hub, and verify existing paired Phone + PC reconnect without re-pairing.
- [ ] **Device Revocation Drill**: Trigger `DELETE /devices/{id}` from Desktop Settings (or Hub API), verify target device disconnects immediately with WS close `1008`, clears local `safeStorage`/`flutter_secure_storage` auth token, transitions UI cleanly back to onboarding, and rejects stale ticket requests.
- [ ] **Hardware Matrix Sign-off**: Complete and archive `docs/HARDWARE_VERIFICATION.md` with physical Android + Windows device details and real LAN + Caddy TLS verification.
