# Beru — Unified Cross-Device AI Assistant

> A privacy-first, local-first voice assistant that seamlessly bridges Android mobile and Windows PC with an on-premises Hub, hybrid intent routing, and 12+ built-in skills.

[![CI](https://github.com/sanjaykumarbollam21/Beru/actions/workflows/ci.yml/badge.svg)](https://github.com/sanjaykumarbollam21/Beru/actions/workflows/ci.yml)
[![Python 3.11+](https://img.shields.io/badge/python-3.11%2B-blue.svg)](https://www.python.org/)
[![Flutter 3.x](https://img.shields.io/badge/flutter-3.x-blue.svg)](https://flutter.dev/)
[![License: MIT](https://img.shields.io/badge/license-MIT-green.svg)](LICENSE)

---

## Overview

Beru is an agentic, cross-device assistant that runs entirely on your local network. It connects an **Android phone** and a **Windows PC** through a central **FastAPI Hub**, enabling you to issue a voice command on one device and have it execute on another — without sending your data to any cloud service.

```
┌─────────────────┐          LAN WebSocket          ┌──────────────────┐
│  Android Phone  │◄───────────────────────────────►│   Beru Hub       │
│  (Flutter App)  │      wss://192.168.x.x:8000     │   (FastAPI/Py)   │
└─────────────────┘                                  └──────────────────┘
                                                              ▲
┌─────────────────┐          LAN WebSocket                    │
│  Windows PC     │◄─────────────────────────────────────────►│
│  (Electron App) │      wss://192.168.x.x:8000              │
└─────────────────┘                                           │
```

---

## Features

| Category | Features |
|---|---|
| **Voice** | Wake word ("Hey Beru"), Silero VAD, Groq Whisper STT → local faster-whisper fallback, Piper neural TTS |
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
Beru/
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
├── beru_mobile/            # Flutter Android client
│   ├── lib/                # Dart source (onboarding, voice, skills bridge)
│   └── android/            # Kotlin native bridge, permissions, manifest
├── beru_desktop/           # Electron Windows client
│   ├── main.js             # Tray, IPC, power monitoring
│   ├── skills/             # Desktop skill handlers (timer, DND, media, files)
│   └── renderer/           # HTML/JS UI (onboarding, calls overlay, orb)
├── tests/                  # pytest suite (225 tests)
├── migrations/             # Alembic DB migrations
├── deploy/                 # Dockerfile, docker-compose, Caddyfile
├── docs/                   # Architecture, setup, troubleshooting, spec
└── scripts/                # run_hub.ps1 launcher
```

---

## Quick Start

### Prerequisites

| Tool | Version |
|---|---|
| Python | 3.11+ |
| Node.js | 18+ |
| Flutter | 3.x |
| Android SDK | API 26+ |

### 1. Start the Hub

```powershell
# Windows — creates firewall rule automatically on first run
cd Beru
pip install -r requirements.txt
.\scripts\run_hub.ps1
```

> The hub binds to `0.0.0.0:8000`. If port 8000 is blocked by Hyper-V, run `net stop winnat` in Admin PowerShell first, or change the port in `run_hub.ps1`.

### 2. Install the Android App

```bash
cd beru_mobile
flutter pub get
flutter build apk --debug
adb install -r build/app/outputs/flutter-apk/app-debug.apk
```

### 3. Install the Windows Desktop App

```bash
cd beru_desktop
npm install
npm start          # development
npm run dist       # build NSIS installer
```

### 4. Pair Devices

1. Open the Android app → Hub Connection → enter your LAN IP (e.g. `http://192.168.1.x:8000`)
2. Register the first device or use the 6-character pairing code shown by `python -m hub.cli pair-code`
3. Open the Windows app → follow the same onboarding flow with the same Hub URL

---

## Running Tests

```bash
# Hub (Python)
python -m pytest tests/ -q

# Desktop (Node)
cd beru_desktop && npm test

# Mobile (Flutter)
cd beru_mobile && flutter test --exclude-tags golden

# Android native (JVM)
cd beru_mobile/android && ./gradlew testDebugUnitTest

# Lint
python -m ruff check hub/ tests/ scripts/
```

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
