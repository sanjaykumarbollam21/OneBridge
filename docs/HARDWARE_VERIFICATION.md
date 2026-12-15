# OneBridge Hardware Verification Checklist

Record exact device hardware, OS builds, and drivers before executing Priority 2 tests. Do not mark any item `PASS` based solely on mocked or emulator tests.

## Test Environment Metadata

| Field | Value |
|---|---|
| Test Run Date (UTC) | `YYYY-MM-DD` |
| Tester | `Name / Handle` |
| **Android Device Model** | `` |
| **Android OS Version & API Level** | `minSdk=26+ (record exact Android 8–15 version)` |
| **Android OEM ROM / Skin** | `(e.g., Pixel Stock, Samsung One UI 6, MIUI/HyperOS)` |
| **Windows PC Model** | `` |
| **Windows Edition & Build** | `(e.g., Windows 11 Pro 23H2 Build 22631)` |
| **PC Audio Input / Output Driver** | `` |
| **Hub Host OS & Python Version** | `` |
| **Network / Router Topology** | `(e.g., 5 GHz Wi-Fi LAN / Caddy HTTPS internal TLS)` |

---

## Priority 2 Verification Matrix

| # | Capability / Flow | Verification Steps | Expected Result | Status | Failure Notes / Regression Test Added |
|---|---|---|---|---|---|
| 1a | Notification Listener: Receive & Filter | Grant `NotificationListenerService`; allow `com.whatsapp`; keep banking/OTP test apps blocked; send WhatsApp text + OTP SMS (`"OTP is 482910"`). | WhatsApp card appears on Desktop; blocked app & OTP alerts never reach Desktop (`notifications_filtered_total` increments). | `[ ] PASS / [ ] FAIL` | `` |
| 1b | Notification Listener: Reply & Dismiss | Reply `"On my way"` from Desktop card; trigger another notification and click Dismiss; test dismissing/replying after clearing on phone. | Reply sends via Android RemoteInput; active notification dismisses; cleared notification returns `NOTIFICATION_EXPIRED`. | `[ ] PASS / [ ] FAIL` | `` |
| 1c | Notification Listener: Reconnect Snapshot | Drop Desktop WS for 5s and reconnect. | Hub delivers active mirrored snapshot without duplicates (`hub/notifications/relay.py`). | `[ ] PASS / [ ] FAIL` | `` |
| 2a | Calls: Ringing & Caller Masking | Place call from saved Contact + unsaved number (`+91...9876`). | Overlay displays contact label and `••••• 9876`; Hub logs and `/metrics` contain zero raw numbers. | `[ ] PASS / [ ] FAIL` | `` |
| 2b | Calls: Answer & Reject | Trigger two incoming calls; click Answer on first, Reject on second; verify already-ended call click. | Android accepts/rejects via `TelecomManager`; ended call gracefully clears Desktop overlay (`CALL_ENDED`). | `[ ] PASS / [ ] FAIL` | `` |
| 2c | Calls: Dialer-Only Emergency Guard | Trigger `make_call` for `112` and `+91 100`. | Hub forces `dial_only=true`; Android opens Dialer (`Intent.ACTION_DIAL`, never auto-calls); reply is `"Opened the dialer. Tap call to confirm."`. | `[ ] PASS / [ ] FAIL` | `` |
| 3a | SMS: Multipart Send & `SENT` Broadcast | Send >160 char SMS to saved contact; confirm soft/hard card. | `SmsManager` sends multipart SMS; `ACTION_SMS_SENT` emits `sms_sent_result (ok: true)`; 1st send `hard` confirm, repeat recipient `soft`. | `[ ] PASS / [ ] FAIL` | `` |
| 3b | SMS: Quota Enforcement | Exhaust hourly quota (5/hr) or check `GET /sms/quota`, then attempt another send. | Hub blocks 6th SMS with hourly quota error before dispatching to Android. | `[ ] PASS / [ ] FAIL` | `` |
| 4a | Audio: `AudioRecord` Capture | Tap Ember Orb on Android, speak command for 2s, wait 800ms silence. | 16 kHz mono PCM streams over `com.onebridge.assistant/audio` -> `/voice`; VAD endpoints & STT transcribes cleanly. | `[ ] PASS / [ ] FAIL` | `` |
| 4b | Audio: `AudioTrack` & `TextToSpeech` | Run both `tts: "client"` (Android TTS) and `tts: "hub"` (Piper stream via `AudioTrack`). | Clear audio output on phone speaker; capture stays paused cleanly during playback. | `[ ] PASS / [ ] FAIL` | `` |
| 5 | Permissions: Full Rationale & Special Grants | Walk onboarding permissions; test `quick_settings` (`wifi`, `bluetooth`, `mobile_data`, `brightness` before & after `WRITE_SETTINGS`), `send_whatsapp` (installed & uninstalled). | `wifi`/`bluetooth`/`mobile_data` open OS panels (`opened_ui` → `"Opened the Wi-Fi panel, tap to switch."`); `brightness` returns `permission_missing` until granted, then `done`; uninstalled WhatsApp returns `unsupported`. | `[ ] PASS / [ ] FAIL` | `` |
| 6 | Foreground Service: Sticky Survival, Tap to Talk & Reboot | Lock screen for 15 min with battery exemption; tap notification **Tap to Talk**; reboot phone. | Service remains alive; Tap to Talk triggers orb capture; reboot either restarts service or shows Tap-to-Resume notification (`BootReceiver`). | `[ ] PASS / [ ] FAIL` | `` |
| 7a | Electron: `globalShortcut` Fallback | Test `Super+Alt+B`; occupy primary hotkey and restart → verify fallback (`CommandOrControl+Shift+Space`); occupy both → check warning. | Fallback registers automatically; double-conflict displays OS notification + tray/UI `hotkeyWarning`. | `[ ] PASS / [ ] FAIL` | `` |
| 7b | Electron: `ms-settings:`, Overlay Focus & Web Audio | Trigger `quick_settings` (`wifi`, `data`, `brightness`) + `toggle_dnd`; show overlay over fullscreen window; speak via Web Audio mic. | Settings/Focus Assist URIs launch; overlay appears cleanly; 16 kHz PCM transcribes on Hub and plays TTS reply. | `[ ] PASS / [ ] FAIL` | `` |
| 8 | Pairing: Real Camera QR over LAN + Caddy TLS | Start `deploy/docker-compose.yml` (`hub` + `caddy` `tls internal`), trust root cert on phone/PC, scan PC QR from Android `MobileScanner`. | QR scans via camera, pairs via `POST /pair/complete`, connects over `wss://<LAN-IP>/ws?ticket=...`. | `[ ] PASS / [ ] FAIL` | `` |
| 9 | End-to-End Continuity Flow | On real Phone + PC: voice command -> 10 MB encrypted file transfer -> notification reply -> `continue_on_device` handover. | All 4 cross-device flows succeed cleanly on LAN with zero leaked PII in logs. | `[ ] PASS / [ ] FAIL` | `` |

---

## Voice & Phase B Agentic Verification (Manual Desktop + Cross-Device Skills)

| # | Test Area | Sample Utterances / Actions | Expected Result | Status | Failure Notes |
|---|---|---|---|---|---|
| V1 | Manual Desktop voice start/stop | Click orb / **Talk** button / `Super+Alt+B` (or `Ctrl+Shift+Space`); verify Settings shows manual activation with no wake toggle. | Draggable overlay appears, mic captures only while active, stops cleanly on **Stop**/pause, uses `local_whisper` or `GeminiSTTProvider` (no Groq/AssemblyAI STT). | `[ ] PASS / [ ] FAIL` | `` |
| V2 | Open app by name (Phone + PC) | PC: *"please open Google Chrome on my pc"* / *"launch VS Code on laptop"*; Phone: *"open Spotify app on my phone"* / *"kholo WhatsApp on phone"*. | Launches requested app; unknown apps return `unsupported`. | `[ ] PASS / [ ] FAIL` | `` |
| V3 | WhatsApp / SMS confirmation | *"please send whatsapp to Alice Smith saying reached safely"* / *"text Mom saying on my way"* / *"Ravi Kumar ko whatsapp pe hello bhejo"*. | Always prompts hard confirmation before opening WhatsApp (`"Message is ready, tap send."`) or sending SMS (`"SMS sent."`). | `[ ] PASS / [ ] FAIL` | `` |
| V4 | File search / open file / open folder | *"resume file khojo"*, *"open resume.pdf on my pc"*, *"show my documents folder"* (plus confirm `"..\\.."` fails safely). | Bounded search + safe approved-root opening only (`Downloads`, `Documents`, `Desktop`). | `[ ] PASS / [ ] FAIL` | `` |
| V5 | Web search / open website | *"search on youtube for lofi beats on pc"*, *"open github.com on my pc"* (rejects `javascript:` / `file:`). | Browser opens `https://...` cleanly and speaks search/website result. | `[ ] PASS / [ ] FAIL` | `` |
| V6 | PC window controls & live telemetry | *"show desktop"*, *"snap window left"*, *"minimize window"*, *"maximize window"*, *"snap window right"*, *"sleep display"*; check Devices card battery/Wi-Fi badge. | Safe Windows APIs perform each action cleanly; Desktop Devices displays live phone battery % / charging / Wi-Fi state. | `[ ] PASS / [ ] FAIL` | `` |
