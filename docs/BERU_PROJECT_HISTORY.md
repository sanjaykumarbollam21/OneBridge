# Beru — Full Project Build History

> **What is Beru?**  
> A voice-first, cross-device AI personal assistant operating across an **Android phone** (Flutter) and a **Windows PC** (Electron), all coordinated by a central **FastAPI hub**. The project was built phase-by-phase across seven complete phases, from raw WebSocket plumbing to production hardening.

---

## Stack Overview

| Layer | Technology |
|---|---|
| Hub server | Python 3.14, FastAPI, Starlette WebSockets, SQLAlchemy/SQLite |
| Mobile client | Flutter (Kotlin/Android native interop) |
| Desktop client | Electron (Node.js, JavaScript) |
| Speech-to-text | Groq Whisper API → `faster-whisper` local fallback |
| Text-to-speech | Piper neural TTS (hub/desktop), Android TTS (mobile) |
| Voice Activity Detection | Silero VAD + energy fallback |
| LLM | Groq (Mixtral/Llama) → Gemini → Ollama local fallback |
| Encryption | `cryptography` (Fernet / AES-128-CBC + HMAC) |
| Testing | pytest (103 tests), Flutter (1 widget test), Android (0 JUnit tests), Electron (6 Node tests) |
| Packaging | Docker Compose + Caddy TLS, Electron-builder NSIS, GitHub Actions CI/CD |

---

## Phase 1 — Hub, Pairing & Cross-Device Command Routing

**Goal:** A FastAPI server where devices pair, register capabilities, and relay commands to each other. No voice, no UI, no LLM yet.

### What was built

| File | Purpose |
|---|---|
| [`hub/main.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/hub/main.py) | App entry point, router mounting, lifespan hooks |
| [`hub/config.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/hub/config.py) | Settings via environment variables |
| [`hub/db.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/hub/db.py) | SQLite models: `User`, `Device`, `PairingCode` |
| [`hub/auth.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/hub/auth.py) | Token creation (`secrets.token_urlsafe`), SHA-256 hashing, device auth |
| [`hub/pairing.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/hub/pairing.py) | QR code generation (base64 PNG data URI), pairing code endpoints |
| [`hub/registry.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/hub/registry.py) | In-memory online device map, disconnect triggers |
| [`hub/router.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/hub/router.py) | Command routing: target resolution, capability allowlist, 10s timeout |
| [`hub/ws.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/hub/ws.py) | WebSocket gateway (`/ws`), heartbeat liveness, device list broadcasts |
| [`hub/schemas.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/hub/schemas.py) | Pydantic message models for all WS frames |

### HTTP API

- `POST /register-first-device` — bootstrap first device, returns `{user_id, device_id, token}`
- `POST /pair/start` — creates 6-char code + QR, 60-second expiry
- `POST /pair/complete` — second device joins same user via code

### WebSocket Protocol (`/ws`)

| Frame | Direction | Purpose |
|---|---|---|
| `devices` | Hub → Device | Broadcasts online device list on connect/disconnect |
| `command` | Device → Hub | Route a command to target (`windows`/`android`/`self`/`<device_id>`) |
| `execute` | Hub → Target | Dispatch command for execution |
| `result` | Target → Hub | Report execution result |
| `command_status` | Hub → Sender | Relay final status (`ok`/`offline`/`error`/`timeout`) |
| `heartbeat` | Device → Hub | 15s keepalive; 2 missed = disconnect + broadcast |

### Routing Rules
- Route by platform (`windows`/`android`), picks most-recently-seen device if multiple
- Capability check: hub blocks commands for unregistered capabilities before relaying
- 10-second command timeout; hub auto-responds with `{status: "error", error: "timeout"}`

### Tests written
- [`tests/test_pairing.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/tests/test_pairing.py) — Pairing flow, code expiry, reuse rejection
- [`tests/test_routing.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/tests/test_routing.py) — WS routing, timeout, heartbeat, device list broadcasts
- [`tests/test_auth.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/tests/test_auth.py) — Token creation and validation
- [`tests/test_migrations.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/tests/test_migrations.py) — Alembic schema migration

---

## Phase 2 — Skills Framework, Hybrid Intent Routing & Confirmation Gate

**Goal:** Type a natural-language command on any device; the hub understands it, picks the right target, and executes it. Still no voice.

### What was built

| File | Purpose |
|---|---|
| [`hub/skills/base.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/hub/skills/base.py) | Skill base class & global registry |
| [`hub/skills/system.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/hub/skills/system.py) | `lock_device`, `set_volume`, `open_app`, `toggle_flashlight` |
| [`hub/skills/reminders.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/hub/skills/reminders.py) | `set_alarm`, `set_reminder` |
| [`hub/skills/messaging.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/hub/skills/messaging.py) | `send_message` (WhatsApp intent) |
| [`hub/intent/rules.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/hub/intent/rules.py) | Regex patterns + RapidFuzz fuzzy matching |
| [`hub/intent/llm_router.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/hub/intent/llm_router.py) | LLM tool-calling fallback (Groq → Gemini → Ollama) |
| [`hub/intent/resolver.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/hub/intent/resolver.py) | Merges rule + LLM results into final `Intent` |
| [`hub/llm/provider.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/hub/llm/provider.py) | Abstract `LLMProvider` interface |
| [`hub/llm/groq.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/hub/llm/groq.py) | Groq provider |
| [`hub/llm/gemini.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/hub/llm/gemini.py) | Gemini provider |
| [`hub/llm/ollama.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/hub/llm/ollama.py) | Ollama local fallback |
| [`hub/dialog.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/hub/dialog.py) | Per-user multi-turn conversation state & slot filling |
| [`hub/confirm.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/hub/confirm.py) | Confirmation gate: `none` / `soft` / `hard` with 30s timeout |

### Skills Framework
Each skill declares:
- `name`, `description` (injected into LLM as tool descriptor)
- `parameters` — Pydantic model for validated inputs
- `target_platform` — `windows` | `android` | `any`
- `confirmation` — `none` | `soft` (3s cancelable) | `hard` (explicit yes/no)

### Hybrid Intent Engine (Two-Tier)
1. **Fast rule matcher** (offline, zero cost): regex + RapidFuzz. Confidence ≥ 0.75 → skip LLM
2. **LLM fallback** (Groq → Gemini → Ollama): injected skill schemas as tools, supports multi-step, contextual

### Tests written
- [`tests/test_skills.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/tests/test_skills.py)
- [`tests/test_intent.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/tests/test_intent.py)
- [`tests/test_dialog.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/tests/test_dialog.py)

---

## Phase 3 — Voice Input & Output

**Goal:** Speak a command to Beru on phone or PC; audio gets transcribed and run through the Phase 2 text pipeline; hear a spoken reply.

### What was built

| File | Purpose |
|---|---|
| [`hub/voice/vad.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/hub/voice/vad.py) | Silero VAD wrapper; 800ms silence end, 15s hard cap |
| [`hub/voice/session.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/hub/voice/session.py) | Spoken dialogue turn state; spoken `yes`/`cancel` confirmation classifier |
| [`hub/voice/ws_voice.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/hub/voice/ws_voice.py) | Full-duplex `/voice` WebSocket: streamed PCM → events, ticket auth |
| [`hub/voice/stt/base.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/hub/voice/stt/base.py) | Abstract `STTProvider` |
| [`hub/voice/stt/groq_stt.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/hub/voice/stt/groq_stt.py) | Groq Whisper cloud STT (primary) |
| [`hub/voice/stt/local_whisper.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/hub/voice/stt/local_whisper.py) | `faster-whisper` local fallback |
| [`hub/voice/tts/base.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/hub/voice/tts/base.py) | Abstract `TTSProvider` |
| [`hub/voice/tts/piper_tts.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/hub/voice/tts/piper_tts.py) | Piper neural TTS for hub/desktop |
| [`beru_desktop/voice/audio_capture.js`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/beru_desktop/voice/audio_capture.js) | Desktop audio capture |
| [`beru_desktop/voice/hotkey.js`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/beru_desktop/voice/hotkey.js) | Global push-to-talk hotkey (default activation method) |
| [`beru_desktop/voice/tts_player.js`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/beru_desktop/voice/tts_player.js) | Desktop TTS audio playback |
| [`beru_desktop/voice/voice_client.js`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/beru_desktop/voice/voice_client.js) | Desktop voice WebSocket client |

### Key Design Decisions
- **Wake phrase** "Hey Beru" is stripped before passing to the intent pipeline
- **Desktop**: hotkey by default; wake word opt-in (added in Phase 5)
- **Mobile**: native `BeruForegroundService.kt` persists in background
- Spoken confirmation ("yes"/"cancel") handled in-band without re-triggering wake detection

### Tests written
- [`tests/test_vad.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/tests/test_vad.py)
- [`tests/test_stt.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/tests/test_stt.py)
- [`tests/test_voice_session.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/tests/test_voice_session.py)

---

## Phase 4 — File Transfer, Clipboard Sync & Session Handover

**Goal:** Make Beru feel like one assistant across two devices. Send named files, sync clipboard, hand over tasks between devices.

### What was built

#### File Transfer
| File | Purpose |
|---|---|
| [`hub/transfer/api.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/hub/transfer/api.py) | `PUT /transfer/{id}/chunk/{n}` upload, `GET /transfer/{id}/download` with Range, `POST /transfer/{id}/ack` |
| [`hub/transfer/store.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/hub/transfer/store.py) | Fernet at-rest chunk encryption, background sweeper (24h TTL) |
| [`hub/transfer/models.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/hub/transfer/models.py) | Transfer state records & Pydantic schemas |
| [`hub/skills/files.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/hub/skills/files.py) | `find_file`, `send_file` skills |
| [`beru_desktop/files/transfer_client.js`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/beru_desktop/files/transfer_client.js) | Desktop transfer client |
| [`beru_desktop/files/file_index.js`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/beru_desktop/files/file_index.js) | Desktop folder index for file search |

**Security/integrity:** SHA-256 on arrival, AES-128-CBC + HMAC (Fernet), 500 MB cap, delivery-ack-then-purge pattern.

#### Clipboard Sync
| File | Purpose |
|---|---|
| [`hub/clipboard/sync.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/hub/clipboard/sync.py) | In-memory store; `clipboard_update` → `clipboard_push` fan-out |
| [`hub/skills/clipboard.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/hub/skills/clipboard.py) | `copy_to_device`, `paste_from_device` skills |
| [`beru_desktop/clipboard/clipboard_watcher.js`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/beru_desktop/clipboard/clipboard_watcher.js) | Desktop clipboard change listener |

**Loop prevention:** origin device ID filter + SHA-256 content deduplication, 5-second window. Strictly in-memory (10-min TTL, 100 KB max item, zero disk logging).

#### Session Handover
| File | Purpose |
|---|---|
| [`hub/handover/session.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/hub/handover/session.py) | Handover record & state snapshot schema |
| [`hub/handover/manager.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/hub/handover/manager.py) | Handover manager, `active_device` tracking |
| [`hub/skills/handover.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/hub/skills/handover.py) | `continue_on_device` skill |
| [`beru_desktop/handover/handover_client.js`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/beru_desktop/handover/handover_client.js) | Desktop handover receiver |

Transfers: dialog state, active web links, multi-step execution plans, app intents.

### Demo
[`demo_phase4.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/demo_phase4.py) — End-to-end simulated demonstration

### Tests written
- [`tests/test_transfer.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/tests/test_transfer.py)
- [`tests/test_clipboard.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/tests/test_clipboard.py)
- [`tests/test_handover.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/tests/test_handover.py)

---

## Phase 5 — Wake Word Arbitration & Personalization

**Goal:** When multiple Beru devices hear "Hey Beru", exactly one answers. Beru adapts to user habits through explicit, inspectable preferences.

### What was built

#### Wake Word Arbitration
| File | Purpose |
|---|---|
| [`hub/wake/models.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/hub/wake/models.py) | `WakeClaim`, `WakeDecision` data models |
| [`hub/wake/scoring.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/hub/wake/scoring.py) | Weighted score: detector (0.45) + signal (0.30) + context (0.25); hysteresis |
| [`hub/wake/arbiter.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/hub/wake/arbiter.py) | 250ms arbitration window; win/lose dispatch; runner-up promotion |
| [`beru_desktop/wake/wake_word.js`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/beru_desktop/wake/wake_word.js) | Desktop opt-in wake word detector |
| [`beru_desktop/wake/wake_claim_client.js`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/beru_desktop/wake/wake_claim_client.js) | Desktop wake claim submission |

**Arbitration algorithm:**
- 250ms window collects `wake_claim` frames from all online devices
- Score = `0.45 × detector_confidence + 0.30 × signal_level + 0.25 × context_score`
- Context score factors: active device (+), screen on/in-use (+), charging (+)
- **Hysteresis:** +0.10 bonus for the previous 10-second winner (keeps answers stable mid-dialogue)
- **Cooldown:** 2-second window drops duplicate claims from same utterance
- **Failure recovery:** winner sends `wake_failed` within 2s → runner-up is promoted
- **Manual overrides:** pin preferred wake device or disable wake word per device

#### Personalization
| File | Purpose |
|---|---|
| [`hub/personalization/store.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/hub/personalization/store.py) | Preference, fact & routine storage with export |
| [`hub/personalization/learner.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/hub/personalization/learner.py) | 3-repeat correction tracker; sequence routine suggestions |
| [`hub/personalization/routines.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/hub/personalization/routines.py) | Multi-step routine validator & sequential executor |
| [`hub/personalization/context.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/hub/personalization/context.py) | Filtered prompt context builder (500-token cap) |
| [`hub/personalization/api.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/hub/personalization/api.py) | REST: view, edit, `POST /personalization/export`, `DELETE /personalization` |
| [`hub/skills/personal.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/hub/skills/personal.py) | `remember`, `forget`, `recall`, `list_preferences`, routine skills |
| [`beru_desktop/settings/personalization_view.js`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/beru_desktop/settings/personalization_view.js) | Desktop settings UI |

**Personalization capabilities:**
- Device aliases ("work PC"), default skill targets, preferred apps, contact nicknames, reply style, quiet hours
- **Transparent learning:** 3 identical corrections → one suggestion prompt. Explicit "yes" saves it (`source: learned`). "No" suppresses for 30 days. Zero transcript retention.
- **Routines:** named multi-step skill sequences; `hard` steps require confirmation; stops on failure. 2+ skills within 5m on 3 days → single suggestion.
- **Privacy:** full per-user isolation, zero fact/preference values in logs, hard-confirmed `DELETE /personalization` for reset.

### Demo
[`demo_phase5.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/demo_phase5.py)

### Tests written
- [`tests/test_arbiter.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/tests/test_arbiter.py)
- [`tests/test_personalization.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/tests/test_personalization.py)
- [`tests/test_routines.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/tests/test_routines.py)

---

## Phase 6 — Hardening, Reliability & Packaging

**Goal:** Secure, reliable, observable, production-ready packaging.

### What was built

#### Security Hardening
| File | Purpose |
|---|---|
| [`hub/security/tickets.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/hub/security/tickets.py) | Single-use 30s WebSocket tickets (`POST /auth/ticket` → `?ticket=`) |
| [`hub/security/revocation.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/hub/security/revocation.py) | `DELETE /devices/{id}` cuts live WS connections; `POST /devices/{id}/rotate-token` |
| [`hub/security/ratelimit.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/hub/security/ratelimit.py) | Sliding window rate limiter; 5-failed-pairing IP lockout (10 min) |
| [`hub/security/audit.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/hub/security/audit.py) | Append-only structured security event log (no message content) |
| [`hub/security/api.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/hub/security/api.py) | Security REST endpoints |

**Security rules (global overrides across all phases):**
1. Long-lived device tokens **never** in URLs — tickets only
2. Capability allowlist enforced at dispatch (devices execute only declared skills)
3. External data (clipboard, filenames) cannot autonomously trigger skills (prompt injection defense)
4. No raw audio or message transcripts in logs

#### Reliability & Resilience
| File | Purpose |
|---|---|
| [`hub/reliability/breaker.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/hub/reliability/breaker.py) | Circuit breaker (`CLOSED` → `OPEN` → `HALF_OPEN`) for Groq, Gemini, STT, TTS |
| [`hub/reliability/idempotency.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/hub/reliability/idempotency.py) | 5-minute command ID dedup store (prevents duplicate side effects on reconnect) |
| [`hub/reliability/health.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/hub/reliability/health.py) | `GET /health` (liveness, DB status, online counts, breaker states); `GET /metrics` (Prometheus) |

**Offline degradation:** local rule matching + `faster-whisper` + Piper TTS when cloud is unreachable.

#### Backup & Disaster Recovery
| File | Purpose |
|---|---|
| [`hub/backup/backup.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/hub/backup/backup.py) | Nightly encrypted SQLite backup (Fernet), 14-backup retention, `PRAGMA integrity_check` restore |

#### Packaging & Deployment
| File | Purpose |
|---|---|
| [`deploy/docker-compose.yml`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/deploy/docker-compose.yml) | Hub + Caddy production stack |
| [`deploy/Dockerfile`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/deploy/Dockerfile) | Container image |
| [`deploy/Caddyfile`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/deploy/Caddyfile) | Automatic TLS + WebSocket termination |
| [`deploy/.env.example`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/deploy/.env.example) | Documented environment variables |
| [`beru_desktop/electron-builder.yml`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/beru_desktop/electron-builder.yml) | Windows NSIS installer config |
| [`beru_desktop/updater.js`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/beru_desktop/updater.js) | Auto-updater, tray management, sleep/resume power monitoring |
| [`beru_mobile/android/app/src/main/kotlin/.../BeruForegroundService.kt`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/beru_mobile/android/app/src/main/kotlin/com/beru/assistant/BeruForegroundService.kt) | Persistent foreground service, sticky restart |
| [`.github/workflows/ci.yml`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/.github/workflows/ci.yml) | CI: pytest, linting, dependency audit |
| [`.github/workflows/release.yml`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/.github/workflows/release.yml) | Release: multi-platform installer + Docker packaging |

#### Documentation
| File | Purpose |
|---|---|
| [`docs/SETUP.md`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/docs/SETUP.md) | Deployment, Docker Compose, Tailscale, pairing guide |
| [`docs/TROUBLESHOOTING.md`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/docs/TROUBLESHOOTING.md) | Android battery optimization, background killer fixes |
| [`docs/PROTOCOL.md`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/docs/PROTOCOL.md) | Versioned v2.0 WebSocket message schemas & ticket flow |

### Demo
[`demo_phase6.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/demo_phase6.py)

### Tests written
- [`tests/test_security.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/tests/test_security.py)
- [`tests/test_reliability.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/tests/test_reliability.py)
- [`tests/test_backup.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/tests/test_backup.py)
- [`tests/e2e/test_e2e_flow.py`](file:///c:/Users/sanja/OneDrive/Desktop/Beru/tests/e2e/test_e2e_flow.py)

---

## Total Test Coverage

```
pytest tests/ -v
```

**93 tests** across all phases:

| Test File | Phase | Coverage |
|---|---|---|
| `test_pairing.py` | 1 | Pairing flow, code expiry, reuse rejection |
| `test_routing.py` | 1 | WS routing, timeout, heartbeat, device list |
| `test_auth.py` | 1 | Token creation & validation |
| `test_migrations.py` | 1 | Alembic DB schema migrations |
| `test_skills.py` | 2 | Skill validation, Pydantic schemas |
| `test_intent.py` | 2 | Rule matching, LLM fallback chain |
| `test_dialog.py` | 2 | Multi-turn dialog, confirmation gate, slot fill |
| `test_vad.py` | 3 | VAD endpointing, energy detector |
| `test_stt.py` | 3 | Groq → local whisper fallback chain |
| `test_voice_session.py` | 3 | Full voice turn, spoken confirmation |
| `test_transfer.py` | 4 | Chunked upload/download, SHA-256, Fernet |
| `test_clipboard.py` | 4 | Clipboard sync, loop prevention, size cap |
| `test_handover.py` | 4 | Handover flow, active device migration |
| `test_arbiter.py` | 5 | Arbitration, hysteresis, cooldown, promotion |
| `test_personalization.py` | 5 | Preferences, learner, facts, context, privacy |
| `test_routines.py` | 5 | Routine CRUD, resolution, sequence suggestions |
| `test_security.py` | 6 | Tickets, revocation, rotation, lockout |
| `test_reliability.py` | 6 | Idempotency, circuit breaker, health, metrics |
| `test_backup.py` | 6 | Encrypted backup, retention, restore integrity |
| `e2e/test_e2e_flow.py` | 6 | Full cross-device simulation with hardening |

---

## Architecture Diagram

```
┌─────────────────────────────────────────────────────────────────┐
│                        FastAPI Hub                               │
│                                                                   │
│  ┌──────────┐  ┌──────────┐  ┌──────────┐  ┌────────────────┐  │
│  │  Pairing │  │  Auth /  │  │ Security │  │  Reliability   │  │
│  │  QR Code │  │  Tickets │  │  Audit   │  │ CircuitBreaker │  │
│  └──────────┘  └──────────┘  └──────────┘  └────────────────┘  │
│                                                                   │
│  ┌────────────────────────────────────────────────────────────┐  │
│  │                 WebSocket Gateway (/ws)                     │  │
│  │  Routing Engine │ Heartbeat │ Capability Allowlist          │  │
│  └────────────────────────────────────────────────────────────┘  │
│                                                                   │
│  ┌────────────────┐  ┌──────────────┐  ┌──────────────────────┐ │
│  │  Intent Engine │  │  Skills      │  │  Voice (/voice WS)   │ │
│  │  rules → LLM   │  │  system      │  │  VAD → STT → TTS     │ │
│  │  Groq/Gemini/  │  │  reminders   │  │  Groq/faster-whisper │ │
│  │  Ollama        │  │  messaging   │  │  Piper TTS           │ │
│  └────────────────┘  │  files       │  └──────────────────────┘ │
│                       │  clipboard   │                            │
│  ┌────────────────┐  │  handover    │  ┌──────────────────────┐ │
│  │  Wake Arbiter  │  │  personal    │  │  Personalization     │ │
│  │  250ms window  │  └──────────────┘  │  Prefs / Facts /     │ │
│  │  score + hystr │                    │  Routines / Learner  │ │
│  └────────────────┘                    └──────────────────────┘ │
│                                                                   │
│  ┌──────────────┐  ┌────────────┐  ┌──────────┐  ┌──────────┐  │
│  │  File Trans  │  │  Clipboard │  │ Handover │  │  Backup  │  │
│  │  Fernet enc  │  │  In-memory │  │  Manager │  │  Nightly │  │
│  │  SHA-256     │  │  fan-out   │  │  Snap.   │  │  Fernet  │  │
│  └──────────────┘  └────────────┘  └──────────┘  └──────────┘  │
└─────────────────────────────────────────────────────────────────┘
              ▲                              ▲
              │  WebSocket + HTTP            │  WebSocket + HTTP
              ▼                              ▼
   ┌──────────────────┐          ┌──────────────────────┐
   │  Android Phone   │          │   Windows Desktop     │
   │  (Flutter)       │          │   (Electron)          │
   │  foreground task │          │  main.js / preload.js │
   │  wake_claim      │          │  hotkey.js / wake_word│
   │  voice client    │          │  clipboard_watcher    │
   │  transfer client │          │  transfer_client      │
   │  handover client │          │  handover_client      │
   └──────────────────┘          └──────────────────────┘
```

---

---

## Phase 7 — Phone Integration: Notifications, Calls & SMS

**Goal:** Complete native Android phone integration with Windows PC companion: opt-in notification mirroring and remote actions, real-time incoming call management, and secure voice/text SMS skills with strict confirmation and rate limits.

### What was built

| Layer | Subsystem / Files | Purpose |
|---|---|---|
| **Hub Protocols & Relay** | `hub/notifications/relay.py`<br>`hub/notifications/models.py`<br>`hub/notifications/filters.py`<br>`hub/notifications/store.py` | Ring-buffered in-memory notification store (max 200/user), default-deny app allowlist, OTP regex filtering, snapshot on reconnect, and action dispatch. |
| **Call Management** | `hub/calls/relay.py`<br>`hub/skills/calls.py` | Ringing/active/ended call state relay to PC, TelecomManager accept/end command routing, caller name resolution hierarchy. |
| **SMS Telephony** | `hub/skills/sms.py`<br>`hub/router.py` | E.164 phone number normalization (+91 default), 5/hr and 20/day rate limits, short-code & premium blocked prefixes, salted HMAC hash set for repeat senders. |
| **Android Native Engine** | `BeruNotificationListener.kt`<br>`BeruCallMonitor.kt`<br>`BeruTelephonyActions.kt`<br>`BeruNativeBridge.kt` | Android `NotificationListenerService`, `TelephonyCallback` (API 31+) with `PhoneStateListener` fallback, `TelecomManager`, and `SmsManager` multipart SMS with `RECEIVER_NOT_EXPORTED` result broadcast. |
| **Android Foreground Service** | `AndroidManifest.xml`<br>`flutter_foreground_task` | Single unified `specialUse` persistent foreground service with sticky notification keeping background WebSocket and isolates alive. |
| **Desktop Companion** | `beru_desktop/notifications/`<br>`notification_client.js`<br>`beru_desktop/calls/`<br>`call_overlay.js` | Electron notification popups with inline reply input, incoming call banner with Answer/Decline buttons, IPC bridges. |
| **Observability & Metrics** | `hub/reliability/health.py` | Prometheus `/metrics` counters with fixed enum labels: `notifications_relayed_total`, `notifications_filtered_total{reason}`, `notification_actions_total{status}`, `call_actions_total{status}`, `sms_sent_total{status}`, `sms_blocked_total{reason}`. |
| **Security & Privacy Audit** | `tests/test_privacy_audit.py` | AST linter ensuring zero logger variable formatting of sensitive fields, and end-to-end pipeline leak audit asserting 0 markers in logs, metrics, audit, or disk. |

### Confirmation Tiers for SMS
- **Hard Confirmation:** For all new recipients (and after Hub restart). Reads back: recipient name, last 4 digits of phone number, and full message text. Requires explicit "yes".
- **Soft Confirmation:** For repeat recipients previously messaged in current Hub process lifecycle. Reads back name, last 4 digits, message text, with 3-second cancel window before auto-dispatch.

---

## Key Design Principles Applied Throughout

1. **Auth:** Long-lived device tokens never in URLs — always short-lived single-use tickets
2. **Privacy:** Zero raw audio/transcript retention; zero fact values in logs; full user data isolation
3. **Offline-first resilience:** Every cloud provider has a local fallback (LLM → Ollama, STT → faster-whisper, TTS → Piper)
4. **Free & open-source tooling only:** No proprietary SDKs; API keys stay on hub; no committed secrets
5. **Wake phrase:** "Hey Beru" everywhere; hotkey is default on desktop; wake word is opt-in
6. **Loop safety:** Clipboard sync, command idempotency, and wake arbitration all have deduplication guards
