# OneBridge Hub: Setup and Deployment Guide

This guide walks through deploying the OneBridge Hub, setting up TLS termination, and pairing your mobile and desktop devices.

---

## 1. Prerequisites

- A Linux, macOS, or Windows machine to host the Hub (always-on PC, home server, Raspberry Pi 4+, or cloud VPS).
- Docker and Docker Compose (recommended), or Python 3.11+.

---

## 2. Deploying with Docker Compose (Recommended)

1. **Clone the repository:**
   ```bash
   git clone https://github.com/sanjaykumarbollam21/OneBridge.git
   cd deploy
   ```

2. **Configure your environment:**
   Copy `.env.example` to `.env`:
   ```bash
   cp .env.example .env
   ```
   Generate strong encryption keys for at-rest file transfers and nightly database backups:
   ```bash
   python -c "from cryptography.fernet import Fernet; print(Fernet.generate_key().decode())"
   ```
   Add your keys (`ONEBRIDGE_TRANSFER_ENCRYPTION_KEY`, `ONEBRIDGE_BACKUP_ENCRYPTION_KEY`) and optional AI provider keys (`ONEBRIDGE_GEMINI_API_KEY` for optional STT fallback/LLM, `ONEBRIDGE_GROQ_API_KEY` for optional LLM intent fallback only — Groq and AssemblyAI are not used for STT) to `.env` (legacy `BERU_*` and unprefixed aliases remain supported until v1.1).

3. **Start the Hub and TLS Reverse Proxy:**
   ```bash
   docker compose up -d
   ```
   Caddy automatically provisions TLS and proxies HTTPS and WebSocket connections to the Hub.

---

## 3. Remote Access Without Opening Ports

To access your OneBridge Hub outside your home Wi-Fi securely without port-forwarding:

### Option A: Tailscale (Recommended)
1. Install Tailscale on the Hub machine and your phone/laptop.
2. Set `DOMAIN` / `ONEBRIDGE_DOMAIN` in `.env` to your Tailscale MagicDNS name (e.g. `hub.tailnet-xyz.ts.net`).
3. OneBridge devices can connect privately over encrypted WireGuard mesh.

### Option B: Cloudflare Tunnel
1. Run `cloudflared` to expose the Hub HTTPS/WSS port to a custom domain.
2. Set `ONEBRIDGE_HUB_URL=https://onebridge.yourdomain.com` in `.env`.

---

## 4. Pairing Your First Device

1. Open your browser or client app and visit `https://<your-hub-domain>/health` to confirm the Hub is running.
2. On your primary device (e.g. Android phone), register as the first device:
   ```bash
   POST /register-first-device
   {
     "device_name": "Pixel 8 Pro",
     "platform": "android",
     "capabilities": ["lock_device", "set_volume", "open_app"]
   }
   ```
   Save the returned `token`.
3. To pair your Windows PC:
   - Call `POST /pair/start` from the phone. A 6-character code and QR code are displayed.
   - On the PC, enter the code or scan the QR code to pair via `POST /pair/complete`.

---

## 5. Android Release APK Signing (CI / CD)

The release workflow (`.github/workflows/release.yml`) builds a signed release APK when repository secrets are provided:

1. **Generate a release keystore locally (if you don't already have one):**
   ```bash
   keytool -genkey -v -keystore release.jks -keyalg RSA -keysize 2048 -validity 10000 -alias onebridge-key
   ```
2. **Convert the keystore to base64:**
   - On Linux/macOS: `base64 -w 0 release.jks`
   - On Windows (PowerShell): `[Convert]::ToBase64String([IO.File]::ReadAllBytes("release.jks"))`
3. **Add the following GitHub Repository Secrets** under **Settings > Secrets and variables > Actions**:
   - `ANDROID_KEYSTORE_BASE64`: The full base64 string of your keystore file.
   - `ANDROID_KEYSTORE_PASSWORD`: Keystore password.
   - `ANDROID_KEY_ALIAS`: Key alias name (e.g. `onebridge-key`).
   - `ANDROID_KEY_PASSWORD`: Key password.
4. **Safety Guarantee:** Keystores and passwords must **never** be committed to version control. The repository's `.gitignore` explicitly excludes `*.jks`, `*.keystore`, and `key.properties`. If secrets are omitted, the CI pipeline falls back to debug signing for testing.

