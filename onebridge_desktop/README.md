# OneBridge Desktop — Windows Client (Electron)

The Windows desktop client for OneBridge. Runs in the system tray, listens for a global hotkey, and communicates with the OneBridge Hub over a local LAN WebSocket.

---

## Features

- **System Tray** — persistent background process with context menu (Open, Settings, Check for Updates, Quit)
- **Global Hotkey** — `Ctrl+Shift+Space` activates voice input from any window
- **Onboarding UI** — guided pairing flow using 6-character codes with lockout and pending-approval handling
- **Calls Overlay** — floating window for answering or rejecting phone calls mirrored from the Android app
- **Notification Toasts** — sanitised cross-device notifications with Reply/Dismiss actions; lock-screen redaction
- **Ember Orb** — animated voice-state indicator matching the mobile warm design system
- **File Transfer** — receive and open files sent from the phone; background sweeper cleans stale chunks
- **Clipboard Sync** — bi-directional clipboard with loop prevention and 10-minute TTL
- **Session Handover** — receive active task context from the mobile app and continue seamlessly
- **Desktop Skills** — `set_timer`, `toggle_dnd`, `media_control`, `pc_file_and_system`, `web_search`
- **Power Monitoring** — detects sleep/resume and auto-reconnects the WebSocket
- **Single-Instance Lock** — prevents duplicate desktop instances

---

## Project Structure

```
onebridge_desktop/
├── main.js                    # Electron main process: tray, IPC, power, updater
├── updater.js                 # Auto-updater logic
├── package.json
├── renderer/
│   ├── index.html             # Main window shell
│   ├── onboarding.js          # Pairing / registration UI
│   ├── calls_overlay.js       # Floating call management window
│   ├── notifications.js       # Toast notification renderer
│   └── orb_loaders.js         # Ember Orb state animations
├── voice/
│   ├── audio_capture.js       # Microphone capture and VAD
│   ├── voice_client.js        # WebSocket voice session
│   ├── tts_player.js          # TTS audio playback
│   └── hotkey.js              # Global hotkey registration
├── skills/
│   └── desktop_skills_handler.js  # Handlers for desktop-side skills
├── files/
│   ├── file_index.js          # Local folder index for cross-device search
│   └── transfer_client.js     # Chunked encrypted file transfer client
├── handover/
│   └── handover_client.js     # Session handover receive/send
├── wake/
│   ├── wake_word.js           # Wake word detection
│   └── wake_claim_client.js   # Arbitration claim sender
├── settings/
│   └── personalization_view.js # Settings / personalization UI
└── test/
    ├── test_modules.js        # Core module unit tests
    ├── test_notifications.js  # Notification renderer tests
    ├── test_calls_overlay.js  # Calls overlay tests
    ├── test_orb_loaders.js    # Orb animation tests
    ├── test_desktop_onboarding.js # Onboarding flow tests
    └── test_phase8_skills.js  # Phase 8 desktop skill tests
```

---

## Development

### Install Dependencies

```bash
npm install
```

### Run in Development

```bash
npm start
```

### Run Tests

```bash
npm test
```

### Package Windows Installer

```bash
npm run dist
```

Outputs an NSIS installer to `dist/`.

---

## Configuration

The app connects to the OneBridge Hub using the URL saved during onboarding. To reset, delete the app's `userData` directory or use the Settings screen.

Environment variables (optional, for advanced use):

| Variable | Default | Description |
|---|---|---|
| `ONEBRIDGE_HUB_URL` *(alias: `BERU_HUB_URL` deprecated)* | (from onboarding) | Override Hub URL |

---

## Desktop Skills

| Skill | Trigger example | Confirmation |
|---|---|---|
| `set_timer` | "Set a timer for 10 minutes" | None |
| `toggle_dnd` | "Turn on Do Not Disturb" | Soft |
| `media_control` | "Pause the music" | None |
| `pc_file_and_system` | "Take a screenshot" / "Sleep the PC" | None / Hard |
| `web_search_and_weather` | "Search for Python tutorials" | None |

> **Note:** Desktop DND uses the Focus Assist registry key; elevated permissions may be required. The in-app DND indicator is always set as a fallback.
