# OneBridge — Private Cross-Device Continuity & Agentic Assistant

> The private, local-first alternative to Phone Link / Samsung Flow / Asus GlideX, with a bounded voice-first agentic assistant bridging Android mobile and Windows PC through an on-premises FastAPI Hub. *(Formerly built as "Beru"; `BERU_*` environment variable aliases and legacy `beru.db` / `beru_auth.enc` files remain migrated/supported until v1.1.)*

[![CI](https://github.com/sanjaykumarbollam21/OneBridge/actions/workflows/ci.yml/badge.svg)](https://github.com/sanjaykumarbollam21/OneBridge/actions/workflows/ci.yml)
[![Python 3.11+](https://img.shields.io/badge/python-3.11%2B-blue.svg)](https://www.python.org/)
[![Flutter 3.x](https://img.shields.io/badge/flutter-3.x-blue.svg)](https://flutter.dev/)
[![License: MIT](https://img.shields.io/badge/license-MIT-green.svg)](LICENSE)

---

## Overview

OneBridge connects an **Android phone** (Android 8.0+ / `minSdk = 26`) and a **Windows PC** through a self-hosted **FastAPI Hub** on your LAN, enabling notification mirroring, call/SMS continuity, encrypted file transfer, clipboard sync, session handover, and cross-device voice commands without unnecessary cloud dependencies.

```
┌─────────────────┐          LAN WebSocket          ┌──────────────────┐
│  Android Phone  │◄───────────────────────────────►│  OneBridge Hub   │
│  (Flutter App)  │      wss://192.168.x.x:8000     │   (FastAPI/Py)   │
└─────────────────┘                                 └──────────────────┘
                                                              ▲
┌─────────────────┐          LAN WebSocket                    │
│  Windows PC     │◄─────────────────────────────────────────►│
│  (Electron App) │      wss://192.168.x.x:8000               │
└─────────────────┘                                           │
```

---

## Features

| Category | Features |
|---|---|
| **Voice** | Wake phrase (`"Hey OneBridge"` + legacy `"Hey Beru"` alias), Silero VAD, Groq Whisper STT → local `faster-whisper` fallback, Piper neural / Android TTS |
| **Intent** | Regex rules → RapidFuzz fuzzy → LLM tool calling (Groq / Gemini / Ollama) |
| **Skills (Phase 8)** | make_call, send_whatsapp, set_timer, toggle_dnd, quick_settings, media_control, add_calendar_event, navigate_to, web_search, pc_file_and_system |
| **Cross-device** | Route commands from PC to phone and back; wake word arbitration across all devices |
| **File Transfer** | Encrypted chunked transfer (AES-128-CBC + HMAC), resumable, 500 MB cap |
| **Clipboard Sync** | Sub-millisecond fan-out, loop prevention, in-memory only (no disk logging) |
| **Session Handover** | Migrate active tasks between phone and PC mid-conversation |
| **Personalization** | Explicit preference store, transparent learning, named multi-step routines |
| **Security** | Salted HMAC tokens, per-IP rate limiting, ticket-based auth, full audit log |
| **Privacy** | No PII in logs; phone numbers and message bodies always redacted |

---

## Repository Structure

```
OneBridge/
├── hub/                    # FastAPI Hub (Python)
│   ├── main.py             # App entry point, lifespan, middleware
│   ├── pairing.py          # Device registration and pairing flow
│   ├── router.py           # Cross-device command routing
│   ├── skills/             # 12+ skill modules (make_call, send_whatsapp, …)
│   │   └── data/           # Declarative rule patterns (YAML, Hinglish + EN)
│   ├── intent/             # Hybrid intent engine (rules + fuzzy + LLM)
│   ├── voice/              # STT, TTS, VAD, full-duplex WebSocket
│   ├── security/           # Auth, rate-limit, audit, revocation, tickets
│   ├── personalization/    # Preference store, learner, routines
│   ├── reliability/        # Circuit breaker, health checks, idempotency
│   └── wake/               # Wake word arbitration
├── onebridge_mobile/       # Flutter Android client
│   ├── lib/                # Dart source (onboarding, voice, skills bridge)
│   └── android/            # Kotlin native bridge, permissions, manifest
├── onebridge_desktop/      # Electron Windows client
│   ├── main.js             # Tray, IPC, power monitoring
│   ├── skills/             # Desktop skill handlers (timer, DND, media, files)
│   └── renderer/           # HTML/JS UI (onboarding, calls overlay, orb)
├── tests/                  # pytest suite (136 tests across 23 files)
├── migrations/             # Alembic DB migrations
├── deploy/                 # Dockerfile, docker-compose, Caddyfile
├── docs/                   # Architecture, setup, hardware verification checklist, specs
└── scripts/                # run_hub.ps1, relocate_flutter_sdk.ps1, verify.ps1
```

---

## Quick Start

### Prerequisites

| Tool | Version / Path Requirement |
|---|---|
| Python | 3.11+ (`.venv` recommended) |
| Node.js | 20+ |
| Flutter SDK | Stable (3.50.x) installed **outside OneDrive** (e.g., `C:\src\flutter`) |
| `PUB_CACHE` / `GRADLE_USER_HOME` | Outside OneDrive (e.g., `C:\src\.pub-cache`, `C:\src\.gradle`) |
| Android SDK | `minSdk = 26` (Android 8.0+), Java 17+ / Android Studio JBR |

> **Windows OneDrive Notice**: Never place the Flutter SDK, `PUB_CACHE`, or `.gradle` inside `OneDrive` — Files On-Demand reparse points lock Gradle Kotlin caches and `build\unit_test_assets`. Run `.\scripts\relocate_flutter_sdk.ps1` once to migrate an existing OneDrive SDK to `C:\src\flutter`.

### 1. Start the Hub

```powershell
# Windows — creates firewall rule automatically on first run
cd OneBridge
pip install -r requirements.txt
.\scripts\run_hub.ps1
```

> The hub binds to `0.0.0.0:8000`. If port 8000 is blocked by Hyper-V, run `net stop winnat` in Admin PowerShell first, or change the port in `run_hub.ps1`.

### 2. Install the Android App

```bash
cd onebridge_mobile
flutter pub get
flutter build apk --debug
adb install -r build/app/outputs/flutter-apk/app-debug.apk
```

### 3. Install the Windows Desktop App

```bash
cd onebridge_desktop
npm install
npm start          # development
npm run dist       # build NSIS installer
```

### 4. Pair Devices

1. Open the Android app → Hub Connection → enter your LAN IP (e.g. `http://192.168.1.x:8000`)
2. Register the first device or use the 6-character pairing code shown by `python -m hub.cli pair-code`
3. Open the Windows app → follow the same onboarding flow with the same Hub URL

---

## Running Tests & Full Verification

Run all lints and tests from a single command (enforces zero OneDrive SDK/cache paths):

```powershell
# Windows (runs ruff, flake8, pytest, flutter analyze/test, Android JUnit, and Electron npm test)
.\scripts\verify.ps1

# Include debug APK build check
.\scripts\verify.ps1 -BuildApk
```

```bash
# Linux / macOS
make verify
```

Individual suite commands:

```bash
# Hub (Python — 136 tests)
python -m pytest tests/ -q

# Desktop (Node)
cd onebridge_desktop && npm test

# Mobile (Flutter) & Android JVM (JUnit)
cd onebridge_mobile && flutter analyze --no-pub && flutter test --no-pub
cd onebridge_mobile/android && ./gradlew testDebugUnitTest --no-daemon

# Lint (Python)
python -m ruff check hub/ tests/ migrations/
```

See [`docs/HARDWARE_VERIFICATION.md`](docs/HARDWARE_VERIFICATION.md) for the Priority 2 physical Android + Windows hardware verification checklist.

---

## Skills Reference

See [`docs/SKILLS_REFERENCE.md`](docs/SKILLS_REFERENCE.md) for the full skill catalogue including parameters, confirmation tiers, example phrases (English + Hinglish), and platform limits.

---

## Deployment (Self-Hosted)

```bash
# Docker (Hub only)
cd deploy
cp .env.example .env     # fill in GROQ_API_KEY, GEMINI_API_KEY, etc.
docker compose up -d
```

HTTPS termination via Caddy is configured in `deploy/Caddyfile`. See [`docs/SETUP.md`](docs/SETUP.md) for full deployment instructions.

---

## Privacy Commitments

- **No audio stored** — STT is streamed; raw audio is never written to disk
- **No PII in logs** — phone numbers, message bodies, and contact names are always redacted in audit logs
- **Contact resolution is on-device** — phone numbers never leave your phone or reach the Hub
- **LLM calls are opt-in** — the intent engine uses local rules first; LLM fallback requires an API key you provide

---

## Contributing

Pull requests are welcome. Please run `ruff check` and `pytest` before submitting. See [`docs/BERU_SPEC.md`](docs/BERU_SPEC.md) for the design spec and coding conventions.

---

## License

MIT © 2024 Sanjay Kumar Bollam
