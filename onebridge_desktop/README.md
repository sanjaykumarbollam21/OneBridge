# OneBridge Desktop — Windows Client (Electron)

The Windows desktop client for OneBridge. Runs in the system tray, listens for a global hotkey, and communicates with the OneBridge Hub over a local LAN WebSocket.

---

## Features

- **System Tray** — persistent background process with context menu (Open, Settings, Check for Updates, Quit)
- **Global Hotkey & Manual Voice** — `Super+Alt+B` (with `Ctrl+Shift+Space` fallback), orb button, or overlay **Talk/Stop** toggle starts voice explicitly (no always-on wake word)
- **Draggable Floating Overlay** — persisted screen-clamped position, subtle idle dimming, high-contrast active focus, compact Talk/Dismiss actions
- **Desktop Telemetry Surface** — live phone battery percentage, charging state, and Wi-Fi indicator on Devices view & sidebar
- **Onboarding UI** — guided pairing flow using QR code or 6-character codes with lockout and pending-approval handling
- **Calls Overlay** — floating window for incoming, outgoing, and ongoing calls mirrored from Android
- **Notification Toasts** — sanitized cross-device notifications with Reply/Dismiss actions; lock-screen redaction
- **Ember Orb & 3D Stage** — animated voice-state indicator matching the warm Espresso/Caramel/Sand design system
- **File Transfer** — receive and open files sent from the phone (`Open location`); background sweeper cleans stale chunks
- **Clipboard Sync** — bi-directional clipboard with loop prevention and 10-minute TTL
- **Session Handover** — receive active task context from the mobile app and continue seamlessly
- **Desktop Skills** — `open_app`, `open_website`, `web_search`, `find_file`, `pc_file_and_system` (`open_file`, `open_folder`, `show_desktop`, `minimize_window`, `maximize_window`, `snap_left`, `snap_right`, `sleep_display`), `set_timer`, `set_reminder`, `toggle_dnd`, `quick_settings`, `media_control`
- **Power Monitoring** — detects sleep/resume and auto-reconnects the WebSocket
- **Single-Instance Lock** — prevents duplicate desktop instances

---

## Project Structure

```
onebridge_desktop/
├── main.js                    # Electron main process: tray, IPC, power, overlay, updater
├── preload.js                 # Context-isolated IPC bridge
├── env_config.js              # ONEBRIDGE_* / legacy BERU_* env resolution
├── device_telemetry.js        # Phone battery/charging/Wi-Fi telemetry formatter
├── overlay_bounds.js          # Screen-clamped draggable overlay bounds helper
├── registration_client.js     # Pairing, QR session polling, LAN IP recovery
├── updater.js                 # Auto-updater lifecycle
├── package.json
├── calls/
│   └── call_overlay.js        # Incoming/outgoing/ongoing call state controller
├── clipboard/
│   └── clipboard_watcher.js   # Bi-directional clipboard watcher with loop guard
├── files/
│   ├── file_index.js          # Bounded local folder index + path safety checks
│   └── transfer_client.js     # Chunked encrypted file transfer client
├── handover/
│   └── handover_client.js     # Session handover receive/send
├── notifications/
│   └── notification_client.js # Mirrored notification state manager
├── renderer/
│   ├── index.html             # Main desktop UI shell
│   ├── overlay.html           # Floating draggable voice & confirmation overlay
│   └── desktop-app.css        # Warm Espresso/Caramel/Sand theme tokens & 3D stage
├── settings/
│   └── personalization_view.js # Settings / personalization UI controller
├── skills/
│   └── desktop_skills.js      # Windows API skills, file opener, web URL opener
├── voice/
│   ├── audio_capture.js       # 16 kHz mono PCM capture bridge
│   ├── voice_client.js        # Manual /voice WebSocket session + anti-echo ducking
│   ├── tts_player.js          # Web Speech / PCM playback controller
│   └── hotkey.js              # Global hotkey registration + conflict fallback
└── test/
    └── test_modules.js        # Desktop module unit tests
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
| `open_app` | "Launch VS Code" / "Open Chrome" | None |
| `open_website` | "Open github.com" / "Visit https://docs.python.org" | None |
| `web_search` | "Search on youtube for lofi beats" | None |
| `find_file` | "Find file resume.pdf" | None |
| `set_timer` | "Set a timer for 10 minutes" | None |
| `toggle_dnd` | "Turn on Do Not Disturb" | None (`opened_ui`) |
| `media_control` | "Pause the music" | None |
| `pc_file_and_system` | "Open resume.pdf" / "Show desktop" / "Snap window left" / "Take a screenshot" / "Sleep the PC" | None (`Hard` for power & executable files) |

> **Note:** Desktop DND opens Windows Focus Assist settings (`ms-settings:quiethours`) and reports `opened_ui`. Safe PC window controls use Win32 `user32.dll` / `Shell.Application` without unrestricted input automation.
