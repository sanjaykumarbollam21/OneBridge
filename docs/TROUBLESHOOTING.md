# OneBridge: Troubleshooting and Reliability Guide

This document covers common operational issues, device background killers, network switching, and recovery steps.

---

## 1. Android Background Listening & Battery Optimizations

Android device manufacturers aggressively kill background services. For reliable mobile `"Hey OneBridge"` (and legacy `"Hey Beru"`) voice interaction when your screen is locked (note: Windows Desktop uses manual voice activation only with no always-on wake word):

### General (All Android Devices)
1. Go to **Settings > Apps > OneBridge > Battery**.
2. Select **Unrestricted** (or "Don't optimize").
3. Grant **Microphone** permission ("Allow all the time").
4. Allow **Notifications** so the persistent listening indicator remains active.

### Manufacturer-Specific Instructions

#### Samsung (One UI)
1. **Settings > Battery and device care > Battery > Background usage limits**.
2. Tap **Never sleeping apps** and add **OneBridge**.
3. In **Settings > Apps > OneBridge > Mobile data**, enable **Allow background data usage** and **Allow data usage while Data saver is on**.

#### Xiaomi / Poco / Redmi (MIUI / HyperOS)
1. **Settings > Apps > Manage apps > OneBridge**.
2. Enable **Autostart**.
3. Under **Battery saver**, select **No restrictions**.
4. In Security app, lock OneBridge in recent apps view (padlock icon).

#### Google Pixel
1. **Settings > Apps > See all apps > OneBridge > App battery usage**.
2. Select **Unrestricted**.

#### OnePlus / Oppo (OxygenOS / ColorOS)
1. **Settings > Battery > More settings > Optimize battery use**.
2. Find OneBridge and set to **Don't optimize**.
3. In **App management > OneBridge > Battery usage**, turn on **Allow background activity** and **Allow auto-launch**.

### "OneBridge is Not Listening" State
If the Android OS suspends the microphone or kills the background worker, OneBridge displays a persistent notification. Tapping **Tap to Talk** immediately restarts the foreground service and reconnects to the Hub.

---

## 2. Network Transitions (Wi-Fi to Mobile Data)

When switching from home Wi-Fi to cellular data:
- The persistent WebSocket connection drops.
- Both clients (mobile and desktop) implement exponential backoff with jitter (initial retry 1s, doubling up to 30s max).
- Clients immediately refresh the online devices list upon reconnection without blindly resending stale commands.

---

## 3. Windows Desktop Sleep & Resume

- When Windows goes to sleep, Electron's `powerMonitor` detects `suspend` and cleanly closes the connection.
- Upon `resume`, the client waits 2 seconds for network adapters to stabilize, requests a fresh single-use ticket via `POST /auth/ticket`, and re-establishes the WebSocket connection.
- The system tray icon reflects connection state: **Connected**, **Reconnecting**, or **Limited Mode**.

---

## 4. Limited / Offline Mode

If optional cloud providers (Gemini STT/LLM, Groq LLM intent fallback) become unreachable or trip circuit breakers:
- The Hub degrades gracefully into **Limited Mode**.
- Voice commands use local `faster-whisper` STT (when installed), local rule matching, and Piper / on-device TTS.
- OneBridge explicitly informs the user: *"Operating in offline mode. Basic controls remain available."*
- Circuit breakers periodically send trial requests in `HALF_OPEN` state and automatically restore full cloud AI functionality once the providers recover.

---

## 5. Pairing Lockout Recovery

If an IP enters the wrong pairing code 5 times in succession:
- The Hub locks pairing attempts from that IP for 10 minutes.
- To reset immediately, an administrator can restart the Hub or wait for the 10-minute lockout cooldown to expire.

---

## 6. Android Boot and Device Restart Recovery

- **Android 15 (API 35) Restrictions:** Android 15 prohibits `BOOT_COMPLETED` broadcast receivers from launching foreground services of types `dataSync`, `camera`, `mediaPlayback`, `phoneCall`, `mediaProjection`, or `microphone`. However, `specialUse` foreground services remain permitted to launch on boot (per Android 15 behavior changes documentation).
- **OneBridge Boot Flow:** Upon receiving `BOOT_COMPLETED`, OneBridge's `BootReceiver` attempts to start the foreground service automatically via `ContextCompat.startForegroundService`.
- **Graceful Fallback:** If the OS denies background foreground service launch or throws `ForegroundServiceStartNotAllowedException`, `BootReceiver` catches the exception and immediately posts a high-priority *"Tap to resume OneBridge listening"* notification to allow the user to restore connection with a single tap.
