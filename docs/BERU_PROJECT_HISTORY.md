# OneBridge (formerly Beru) — Full Project Build History

> **What is OneBridge?**  
> A private, local-first cross-device continuity & AI personal assistant (alternative to Phone Link / Samsung Flow / Asus GlideX) operating across an **Android phone** (Flutter) and a **Windows PC** (Electron), coordinated by a central **FastAPI hub**. The repository implements Phases 1–8 alongside UX & Product Specification v1.0 across Hub, Mobile, and Desktop.

---

## Stack Overview

| Layer | Technology |
|---|---|
| Hub server | Python 3.15 (CI: 3.14), FastAPI, Starlette WebSockets, SQLAlchemy/SQLite |
| Mobile client | Flutter (`package:material_ui/material_ui.dart`, Kotlin/Android native interop) |
| Desktop client | Electron (Node.js, JavaScript) |
| Speech-to-text | Groq Whisper API → `faster-whisper` local fallback |
| Text-to-speech | Piper neural TTS (`hub/voice/tts/piper_tts.py`), Android `TextToSpeech` + `AudioTrack` (`beru_mobile/android/.../BeruAudioEngine.kt`), Electron renderer Web Speech / `AudioContext` |
| Voice Activity Detection | Silero VAD + energy fallback |
| LLM | Groq → Gemini → Ollama local fallback |
| Encryption | `cryptography` (Fernet / AES-128-CBC + HMAC) |
| Testing | pytest (**136** tests across 23 files), Flutter (**7** tests), Android (**4** JUnit tests in `BeruNativeTest.kt`, unrun locally), Electron (**9** Node test blocks in `test_modules.js`) |
| Packaging | Docker Compose + Caddy TLS, Electron-builder NSIS (`beru_desktop/electron-builder.yml`), GitHub Actions CI/CD |

---

## Phase 1 — Hub, Pairing & Cross-Device Command Routing

**Goal:** A FastAPI server where devices pair, register capabilities, and relay commands to each other.

### What was built

| File | Purpose |
|---|---|
| `hub/main.py` | App entry point, router mounting, lifespan hooks |
| `hub/config.py` | Settings via environment variables |
| `hub/db.py` | SQLite models (`User`, `Device`, `PairingCode`, personalization tables) |
| `hub/auth.py` | Token creation (`secrets.token_urlsafe`), SHA-256 hashing, device auth |
| `hub/pairing.py` | QR code generation (base64 PNG data URI), pairing code endpoints |
| `hub/registry.py` | In-memory online device map, disconnect triggers |
| `hub/router.py` | Command routing: target resolution, capability allowlist, 10s timeout |
| `hub/ws.py` | WebSocket gateway (`/ws`), heartbeat liveness, device list broadcasts |
| `hub/schemas.py` | Pydantic message models for HTTP & WS frames |
| `migrations/versions/001_baseline_schema.py`, `002_notification_allowlist.py` | Alembic baseline schema + persisted notification allowlist migration |

### HTTP API & WebSocket (`/ws`)
- `POST /register-first-device`, `POST /pair/start` (60s expiry + QR), `POST /pair/complete`
- WS frames: `devices`, `command`, `execute`, `result`, `command_status`, `heartbeat` (15s keepalive, 30s timeout)

---

## Phase 2 — Skills Framework, Hybrid Intent Routing & Confirmation Gate

**Goal:** Parse natural-language commands into validated skill plans, enforce confirmation gates, and route across devices.

### What was built

| File | Purpose |
|---|---|
| `hub/skills/base.py` | `Skill` base class & `skill_registry` |
| `hub/skills/system.py` | `lock_device`, `set_volume`, `open_app`, `toggle_flashlight` |
| `hub/skills/reminders.py` | `set_alarm`, `set_reminder` |
| `hub/skills/messaging.py` | `send_message`, `send_whatsapp` |
| `hub/intent/rules.py` | Regex patterns + declarative YAML loader + RapidFuzz fuzzy matching |
| `hub/intent/llm_router.py` | LLM tool-calling fallback (Groq → Gemini → Ollama) |
| `hub/intent/resolver.py` | Merges rule + LLM results into `ResolvedIntent` |
| `hub/llm/` (`provider.py`, `groq.py`, `gemini.py`, `ollama.py`) | LLM provider abstraction & fallback chain |
| `hub/dialog.py` | Per-user multi-turn conversation state & slot filling |
| `hub/confirm.py` | Confirmation gate: `none` / `soft` / `hard` with 30s timeout |

---

## Phase 3 — Voice Input & Output

**Goal:** Stream spoken audio to `/voice`, transcribe with STT fallback, run through the dialog pipeline, and return replies.

### What was built

| File | Purpose |
|---|---|
| `hub/voice/vad.py` | Silero VAD wrapper + energy fallback (800ms silence, 15s hard cap) |
| `hub/voice/session.py` | Spoken turn state, wake phrase stripping (`Hey Beru`), spoken `yes`/`cancel` classifier |
| `hub/voice/ws_voice.py` | Full-duplex `/voice` WebSocket with ticket auth |
| `hub/voice/stt/` (`base.py`, `groq_stt.py`, `local_whisper.py`) | Groq Whisper primary + `faster-whisper` local fallback |
| `hub/voice/tts/` (`base.py`, `piper_tts.py`) | Piper neural TTS for hub/desktop |
| `beru_desktop/voice/` (`audio_capture.js`, `hotkey.js`, `tts_player.js`, `voice_client.js`) | Desktop audio capture (renderer Web Audio PCM), `Super+Alt+B` hotkey (with `CommandOrControl+Shift+Space` fallback), TTS player, `/voice` WS client |
| `beru_mobile/lib/voice/` (`audio_capture.dart`, `tts_player.dart`, `voice_client.dart`, `wake_word_service.dart`) | Mobile push-to-talk policy, Android `AudioRecord`/`TextToSpeech`/`AudioTrack` native bridge, `/voice` ticket-authenticated WS client |

---

## Phase 4 — File Transfer, Clipboard Sync & Session Handover

**Goal:** Cross-device file sharing, in-memory clipboard fan-out, and mid-task handover.

### What was built

| Subsystem | Files |
|---|---|
| **File Transfer** | `hub/transfer/{api.py, store.py, models.py}`, `hub/skills/files.py` (`find_file`, `send_file`), `beru_desktop/files/{transfer_client.js, file_index.js}`, `beru_mobile/lib/files/{transfer_client.dart, file_index.dart}` |
| **Clipboard Sync** | `hub/clipboard/sync.py`, `hub/skills/clipboard.py` (`copy_to_device`, `paste_from_device`), `beru_desktop/clipboard/clipboard_watcher.js`, `beru_mobile/lib/clipboard/clipboard_action.dart` |
| **Session Handover** | `hub/handover/{session.py, manager.py}`, `hub/skills/handover.py` (`continue_on_device`), `beru_desktop/handover/handover_client.js`, `beru_mobile/lib/handover/handover_client.dart` |

*(Note: legacy `demo_phase4.py`, `demo_phase5.py`, and `demo_phase6.py` scripts were removed in repository cleanup commit `87aa18f`.)*

---

## Phase 5 — Wake Word Arbitration & Personalization

**Goal:** Arbitrate multi-device wake claims and store inspectable per-user facts, preferences, and routines.

### What was built

| Subsystem | Files |
|---|---|
| **Wake Arbitration** | `hub/wake/{models.py, scoring.py, arbiter.py}`, `beru_desktop/wake/{wake_word.js, wake_claim_client.js}`, `beru_mobile/lib/wake/wake_claim_client.dart` |
| **Personalization** | `hub/personalization/{store.py, learner.py, routines.py, context.py, api.py}`, `hub/skills/personal.py` (`remember`, `forget`, `recall`, `list_preferences`, `create_routine`, `run_routine`, `delete_routine`), `beru_desktop/settings/personalization_view.js`, `beru_mobile/lib/settings/personalization_screen.dart` |

---

## Phase 6 — Hardening, Reliability & Packaging

**Goal:** Ticket-based WebSocket auth, revocation, rate limiting, circuit breakers, backups, and CI/CD packaging.

### What was built

| Subsystem | Files |
|---|---|
| **Security** | `hub/security/{tickets.py, revocation.py, ratelimit.py, audit.py, api.py}` (`POST /auth/ticket`, `DELETE /devices/{id}`, `POST /devices/{id}/rotate-token`, 5-attempt pairing lockout) |
| **Reliability** | `hub/reliability/{breaker.py, idempotency.py, health.py}` (`GET /health`, `GET /metrics` Prometheus export) |
| **Backup** | `hub/backup/backup.py` (Fernet-encrypted SQLite backup, 14-backup retention, `PRAGMA integrity_check` restore) |
| **Deploy & Docs** | `deploy/{docker-compose.yml, Dockerfile, Caddyfile, .env.example}`, `beru_desktop/{electron-builder.yml, updater.js}`, `scripts/run_hub.ps1`, `.github/workflows/{ci.yml, release.yml}`, `docs/{SETUP.md, TROUBLESHOOTING.md, PROTOCOL.md, LAN_TEST.md, UX_SPEC.md}` |

---

## Phase 7 — Phone Integration: Notifications, Calls & SMS

**Goal:** Opt-in Android notification mirroring and remote actions, incoming call relay, and rate-limited SMS with number masking.

### What was built

| Layer | Files | Purpose |
|---|---|---|
| **Hub Notifications** | `hub/notifications/{models.py, filters.py, store.py, relay.py}`, `hub/skills/notifications.py` | 200-item in-memory ring buffer per user, default-deny allowlist, banking/authenticator blocklist, OTP regex filter, reconnect snapshot, `read_notifications`, `reply_to_notification`, `dismiss_notification`, `clear_notifications` |
| **Hub Calls** | `hub/calls/relay.py`, `hub/skills/calls.py` | Call state relay (`ringing`/`active`/`ended`), `caller_display` masking (`••••• <last4>`), `answer_call`, `reject_call`, `make_call` (emergency `+91`/trunk normalization forced to dialer-only) |
| **Hub SMS** | `hub/skills/sms.py`, `hub/router.py`, `hub/confirm.py` | E.164 normalization (`+91` default), blocked short codes/prefixes, 5/hr & 20/day rate limits, `GET /sms/quota`, ephemeral-salted HMAC repeat-recipient tracking (`hard` vs `soft` confirmation) |
| **Android Native Engine** | `BeruNotificationListener.kt`, `BeruCallMonitor.kt`, `BeruTelephonyActions.kt`, `BeruNativeBridge.kt`, `BeruAudioEngine.kt`, `BeruForegroundService.kt`, `MainActivity.kt`, `AndroidManifest.xml` | Native `NotificationListenerService`, `TelephonyCallback`/`PhoneStateListener`, `TelecomManager` (`ACTION_DIAL` emergency guard), multipart `SmsManager`, `AudioRecord`/`TextToSpeech`/`AudioTrack`, `Settings.Panel` quick settings (`opened_ui`) + `WRITE_SETTINGS` brightness (`done`/`permission_missing`), WhatsApp package install check, unified `specialUse\|microphone` foreground service with `"Tap to Talk"` action |
| **Desktop Companion** | `beru_desktop/notifications/notification_client.js`, `beru_desktop/calls/call_overlay.js` | Mirrored notification cards with inline reply, incoming call banner with Answer/Decline |
| **Metrics & Privacy Audit** | `hub/reliability/health.py`, `tests/test_privacy_audit.py` | Prometheus counters (`notifications_relayed_total`, `notifications_filtered_total`, `notification_actions_total`, `call_actions_total`, `sms_sent_total`, `sms_blocked_total`) + AST/canary privacy audit |

---

## Phase 8 — Extended Skills & UX_SPEC v1.0 Clients

**Goal:** Complete cross-device Phase 8 skills, English + Hinglish declarative patterns, and warm Espresso/Caramel/Sand UIs across Mobile and Desktop.

### What was built

| Layer | Files | Purpose |
|---|---|---|
| **Hub Phase 8 Skills & Rules** | `hub/skills/productivity.py`, `hub/skills/device_control.py`, `hub/skills/messaging.py`, `hub/skills/calls.py`, `hub/skills/data/patterns.yaml`, `docs/SKILLS_REFERENCE.md` | `make_call`, `send_whatsapp`, `set_timer`, `toggle_dnd`, `quick_settings`, `media_control`, `add_calendar_event`, `navigate_to`, `web_search`, `pc_file_and_system`, plus declarative EN + Hinglish YAML patterns |
| **Desktop Handlers & UX** | `beru_desktop/skills/desktop_skills.js`, `beru_desktop/locales/en.json`, `beru_desktop/main.js`, `beru_desktop/preload.js`, `beru_desktop/renderer/{index.html, overlay.html}` | Windows skill execution handlers, floating collapsible sidebar, floating voice/call overlay window, HTML5 Canvas Ember Orb, call/notification/confirmation cards, file dropzone, personalization & Danger Zone |
| **Mobile UX_SPEC v1.0** | `beru_mobile/lib/theme/beru_theme.dart`, `beru_mobile/lib/l10n/{app_en.arb, app_hi.arb, beru_localizations.dart}`, `beru_mobile/lib/widgets/{beru_orb.dart, beru_loaders.dart, beru_floating_nav_bar.dart, confirmation_card.dart}`, `beru_mobile/lib/screens/onboarding_screen.dart`, `beru_mobile/lib/services/native_bridge.dart`, `beru_mobile/lib/main.dart`, `beru_mobile/lib/settings/personalization_screen.dart` | Espresso/Caramel/Sand dark & light themes, 9-state `BeruOrb`, 7 `BeruLoaders`, 4-tab `BeruFloatingNavBar`, 4-step onboarding wizard, soft/hard confirmation cards, EN/HI localization |

---

## Actual Test Coverage

### Hub Python (`pytest tests/ -q` — **136 tests** across 23 files)

| Test File | Phase | Tests | Coverage |
|---|---|---:|---|
| `tests/test_pairing.py` | 1 | 6 | Pairing flow, code expiry, reuse rejection |
| `tests/test_routing.py` | 1 | 9 | WS routing, timeout, heartbeat, device list |
| `tests/test_auth.py` | 1 | 7 | Token creation & ticket validation |
| `tests/test_migrations.py` | 1 | 1 | Alembic baseline schema migration |
| `tests/test_skills.py` | 2 | 9 | Skill validation, Pydantic schemas |
| `tests/test_intent.py` | 2 | 7 | Rule matching, LLM fallback chain |
| `tests/test_dialog.py` | 2 | 5 | Multi-turn dialog, confirmation gate, slot fill |
| `tests/test_vad.py` | 3 | 4 | VAD endpointing, energy detector |
| `tests/test_stt.py` | 3 | 4 | Groq → local whisper fallback chain |
| `tests/test_voice_session.py` | 3 | 5 | Full voice turn, spoken confirmation |
| `tests/test_transfer.py` | 4 | 4 | Chunked upload/download, SHA-256, Fernet |
| `tests/test_clipboard.py` | 4 | 3 | Clipboard sync, loop prevention, size cap |
| `tests/test_handover.py` | 4 | 3 | Handover flow, active device migration |
| `tests/test_arbiter.py` | 5 | 6 | Arbitration, hysteresis, cooldown, promotion |
| `tests/test_personalization.py` | 5 | 8 | Preferences, learner, facts, context, privacy |
| `tests/test_routines.py` | 5 | 3 | Routine CRUD, resolution, sequence suggestions |
| `tests/test_security.py` | 6 | 8 | Tickets, revocation, rotation, lockout |
| `tests/test_reliability.py` | 6 | 6 | Idempotency, circuit breaker, health, metrics |
| `tests/test_backup.py` | 6 | 4 | Encrypted backup, retention, restore integrity |
| `tests/e2e/test_e2e_flow.py` | 6 | 1 | Full cross-device simulation with hardening |
| `tests/test_phase7_notifications_calls_sms.py` | 7 | 5 | Notification filtering, DB allowlist persistence, `read_notifications`, SMS limits/masking, E2E relay & metrics |
| `tests/test_phase8_skills.py` | 8 | 24 | Phase 8 skills, YAML EN/Hinglish rule matching, emergency dialer-only guard, status vocabulary (`done`, `opened_ui`, `unsupported`, `permission_missing`, `failed`) & WhatsApp/panel replies |
| `tests/test_privacy_audit.py` | 7 | 4 | AST logger audit, E2E canary leak audit, LLM-fallback metadata audit, Desktop JS `console.*` privacy audit |

### Client Test Suites
- **Flutter Mobile (`beru_mobile/test/widget_test.dart`)**: **7** tests (`BeruApp`, `OnboardingScreen`, `PersonalizationScreen`, `BeruOrb`, `ConfirmationCard`, `BeruFloatingNavBar`/`BeruLoaders`/`BeruStrings`, `BeruVoiceClient` & `BeruNativeBridgeService` including `quick_settings`, `brightness`/`WRITE_SETTINGS`, `send_whatsapp` missing check, `make_call` `dial_only`).
- **Desktop Electron (`beru_desktop/test/test_modules.js`)**: **9** Node unit test sections (`DesktopFileIndex`, `DesktopTransferClient`, `DesktopHandoverClient`, `WakeWord` + `WakeClaimClient`, `AudioCapture` + `TTSPlayer`, `HotkeyManager` primary/fallback/failure warning, `DesktopClipboardWatcher`, `PersonalizationViewController`, `DesktopSkillExecutor` + `NotificationClient` + `CallOverlayController`).
- **Android Native (`beru_mobile/android/app/src/test/kotlin/com/beru/assistant/BeruNativeTest.kt`)**: **4** JUnit tests (`foregroundServiceActionsAreUnique`, `emergencyNumbersAreBlocked`, `callIntentActionUsesDialerForEmergencyAndDialOnly`, `quickSettingsPanelActionsResolveForWifiBluetoothData`) — *not executed locally due to OneDrive locking the Flutter SDK Gradle cache*.

---

## Known gaps
The following items have not yet been verified on a real physical Android device or live Windows/LAN multi-device session:
- **Android JVM & Device Execution**: `BeruNativeTest.kt` (4 JUnit tests) and `flutter build apk --debug` are blocked in this workspace because the external Flutter SDK lives inside OneDrive (`C:\Users\sanja\OneDrive\Desktop\flutter`), causing Gradle Kotlin cache locks. Moving the Flutter SDK outside OneDrive and running on a physical Android phone is still required to verify:
  - Live `AudioRecord` PCM capture, `AudioTrack`, and `TextToSpeech` playback on device hardware.
  - `TelecomManager.acceptRingingCall()` / `endCall()`, `Intent.ACTION_DIAL` vs `ACTION_CALL`, `Settings.System.canWrite` (`WRITE_SETTINGS`) brightness writes, `Settings.Panel` launches (`wifi`/`bluetooth`/`mobile_data`), WhatsApp package presence checks, multipart `SmsManager` `SENT` broadcasts, and `NotificationListenerService` reply/dismiss actions.
  - `BeruForegroundService` sticky background survival and `"Tap to Talk"` notification action.
- **Desktop Electron Live Runtime & Wake Word Model**:
  - Live Electron `globalShortcut` OS hotkey conflict behavior (`Super+Alt+B` -> `CommandOrControl+Shift+Space` -> warning notification), `ms-settings:` Windows URI launches (including Windows Focus Assist / `quick_settings`), renderer Web Audio `getUserMedia` capture, and floating `overlay.html` window focus handling have only been exercised via Node unit tests with mocks/doubles, not an interactive desktop session.
  - `DesktopWakeWordDetector` in `beru_desktop/wake/wake_word.js` uses pluggable scoring hooks and PCM RMS energy scoring; no pre-trained ONNX `openWakeWord` model file is bundled in the repository.
- **End-to-End Hardware Voice & LAN Session**:
  - Multi-device simultaneous wake-word arbitration, Groq/Piper/local-Whisper real audio round-trips, and real TLS Caddy pairing (`MobileScanner` QR camera scan) on physical Android + Windows hardware on a LAN.
