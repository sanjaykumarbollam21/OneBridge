/**
 * Desktop Voice Client streaming audio to Beru Hub (/voice)
 */

const WebSocket = require("ws");

class DesktopVoiceClient {
  constructor(hubUrl, token, audioCapture, ttsPlayer, language = "auto", options = {}) {
    this.hubUrl = (hubUrl || "").replace(/^http/, "ws");
    this.token = token || "";
    this.audioCapture = audioCapture;
    this.ttsPlayer = ttsPlayer;
    this.language = this._normalizeLanguage(language);
    this.echoCooldownMs = options.echoCooldownMs ?? 450;
    this._now = options.nowFn || (() => Date.now());
    this._duckUntilMs = 0;
    this._pendingPreRoll = null;
    this._isStarting = false;
    this._cancelRequested = false;
    this._endRequested = false;
    this.ws = null;
    this.inSession = false;

    if (this.ttsPlayer && typeof this.ttsPlayer.addPlaybackListener === "function") {
      this.ttsPlayer.addPlaybackListener((active) => {
        if (!active && this.echoCooldownMs > 0) {
          this._duckUntilMs = this._now() + this.echoCooldownMs;
        }
      });
    }

    this.audioCapture.on("data", (chunk) => {
      if (this.isMicDucked()) return;
      if (this.inSession && this.ws && this.ws.readyState === WebSocket.OPEN) {
        this.ws.send(chunk);
      }
    });
  }

  isMicDucked() {
    if (this.ttsPlayer && this.ttsPlayer.isActivePlayback) {
      return true;
    }
    return this._now() < this._duckUntilMs;
  }

  get isBusy() {
    return this.inSession || this._isStarting;
  }

  _normalizeLanguage(lang) {
    const clean = String(lang || "auto").trim().toLowerCase();
    return ["auto", "en", "hi", "te"].includes(clean) ? clean : "auto";
  }

  setLanguage(language) {
    this.language = this._normalizeLanguage(language);
    if (this.inSession && this.ws && this.ws.readyState === WebSocket.OPEN) {
      try {
        this.ws.send(JSON.stringify({ type: "set_language", language: this.language }));
      } catch (_) {}
    }
  }

  setCredentials(hubUrl, token) {
    if (hubUrl !== undefined) {
      this.hubUrl = String(hubUrl || "").replace(/^http/, "ws");
    }
    if (token !== undefined) {
      this.token = String(token || "");
    }
  }

  _emitVoiceError(code, reasonText) {
    this._isStarting = false;
    this.inSession = false;
    if (this.audioCapture) this.audioCapture.stop();
    if (this.onEvent) {
      this.onEvent({ type: "error", code, message: reasonText });
    }
  }

  async startSession(mode = "push_to_talk", tts = "client", language = null, preRollAudio = null) {
    if (this.inSession || this._isStarting) {
      return;
    }
    if (!this.hubUrl || !this.token) {
      console.warn("[VoiceClient] Cannot start voice session: device not registered.");
      this._emitVoiceError("not_registered", "Pair or register this PC with your Hub first.");
      return;
    }
    this._isStarting = true;
    this._cancelRequested = false;
    this._endRequested = false;
    this._ticketAbort = typeof AbortController !== "undefined" ? new AbortController() : null;
    this._pendingPreRoll = preRollAudio && preRollAudio.length ? preRollAudio : null;
    if (this.onEvent) {
      this.onEvent({ type: "connecting" });
    }

    let ticket = null;
    let ticketTimer = null;
    try {
      const httpUrl = this.hubUrl.replace(/^ws/, "http");
      if (this._ticketAbort) {
        ticketTimer = setTimeout(() => {
          try { this._ticketAbort.abort(); } catch (_) {}
        }, 5000);
        if (ticketTimer.unref) ticketTimer.unref();
      }
      const res = await fetch(`${httpUrl}/auth/ticket`, {
        method: "POST",
        headers: {
          "Authorization": `Bearer ${this.token}`,
          "Content-Type": "application/json"
        },
        ...(this._ticketAbort ? { signal: this._ticketAbort.signal } : {})
      });
      if (res.ok) {
        const data = await res.json();
        ticket = data.ticket;
      } else {
        console.error("[VoiceClient] Ticket request rejected:", res.status);
        this._emitVoiceError("ticket_rejected", `Hub rejected voice ticket (${res.status}).`);
        return;
      }
    } catch (e) {
      if (this._cancelRequested || this._endRequested) {
        this._isStarting = false;
        this._cancelRequested = false;
        this._endRequested = false;
        if (this.audioCapture) this.audioCapture.stop();
        if (this.onEvent) this.onEvent({ type: "done" });
        return;
      }
      console.error("[VoiceClient] Failed to acquire ticket:", e && e.name ? e.name : "error");
      this._emitVoiceError("ticket_failed", "Could not reach Hub for voice authentication.");
      return;
    } finally {
      if (ticketTimer) clearTimeout(ticketTimer);
      this._ticketAbort = null;
    }

    if (this._cancelRequested || this._endRequested) {
      this._isStarting = false;
      this._cancelRequested = false;
      this._endRequested = false;
      if (this.audioCapture) this.audioCapture.stop();
      if (this.onEvent) this.onEvent({ type: "done" });
      return;
    }

    if (!ticket) {
      this._emitVoiceError("ticket_missing", "Hub returned an empty voice ticket.");
      return;
    }

    const wsUrl = `${this.hubUrl}/voice?ticket=${ticket}`;
    const socket = new WebSocket(wsUrl);
    this.ws = socket;
    const sessionLang = this._normalizeLanguage(language || this.language);
    this._attachSocketHandlers(socket, mode, tts, sessionLang);
  }

  _attachSocketHandlers(socket, mode = "push_to_talk", tts = "client", language = null) {
    const sessionLang = this._normalizeLanguage(language || this.language);
    socket.on("open", () => {
      this._isStarting = false;
      if (this._cancelRequested || this._endRequested) {
        this._cancelRequested = false;
        this._endRequested = false;
        this.inSession = false;
        if (this.audioCapture) this.audioCapture.stop();
        this._closeSocket();
        if (this.onEvent) this.onEvent({ type: "done" });
        return;
      }
      this.inSession = true;
      this.audioCapture.start();
      socket.send(JSON.stringify({
        type: "voice_start",
        mode: mode,
        tts: tts,
        language: sessionLang
      }));
      if (this._pendingPreRoll && this._pendingPreRoll.length) {
        socket.send(this._pendingPreRoll);
        this._pendingPreRoll = null;
      }
    });

    socket.on("message", (data, isBinary) => {
      if (isBinary) {
        this.ttsPlayer.playAudioChunk(data);
      } else {
        try {
          const parsed = JSON.parse(data.toString());
          this.handleControlMessage(parsed);
        } catch (err) {
          console.error("[VoiceClient] Invalid control JSON:", err && err.name ? err.name : "parse_error");
        }
      }
    });

    socket.on("unexpected-response", (_req, res) => {
      const statusCode = res ? res.statusCode : 0;
      console.error("[VoiceClient] Unexpected HTTP upgrade status:", statusCode);
      if (res && typeof res.resume === "function") res.resume();
      this._emitVoiceError("ws_rejected", `Voice connection rejected (HTTP ${statusCode}).`);
    });

    socket.on("error", (err) => {
      console.error("[VoiceClient] WebSocket error:", err && err.code ? err.code : "ws_error");
      this._emitVoiceError("ws_error", "Voice WebSocket connection error.");
    });

    socket.on("close", () => {
      const wasActive = this.inSession || this._isStarting;
      this._isStarting = false;
      this.inSession = false;
      this.audioCapture.stop();
      if (this.ws === socket) {
        this.ws = null;
      }
      if (wasActive && this.onEvent) {
        this.onEvent({ type: "done" });
      }
    });
  }

  handleControlMessage(msg) {
    const eventType = msg ? msg.type : "unknown";
    console.log("[VoiceClient] Received message type:", eventType);
    if (this.onEvent) this.onEvent(msg);

    if (eventType === "listening") {
      if (this.inSession && this.audioCapture && !this.audioCapture.isCapturing) {
        this.audioCapture.start();
      }
    } else if (eventType === "thinking") {
      if (this.audioCapture && this.audioCapture.isCapturing) {
        this.audioCapture.stop();
      }
    } else if (eventType === "reply") {
      if (msg.speak && msg.tts === "client") {
        this.ttsPlayer.speak(msg.text);
      }
      if (msg.expect_reply) {
        console.log("[VoiceClient] Expecting reply from user, mic remains active...");
      }
    } else if (eventType === "done") {
      this.inSession = false;
      this.audioCapture.stop();
      this._closeSocket();
    } else if (eventType === "error") {
      const errCode = msg && msg.code ? msg.code : "unknown";
      console.error("[VoiceClient] Error type:", errCode);
      this.inSession = false;
      this.audioCapture.stop();
      this._closeSocket();
    }
  }

  _closeSocket() {
    if (this.ws) {
      const sock = this.ws;
      this.ws = null;
      if (typeof sock.close === "function" && (sock.readyState === WebSocket.OPEN || sock.readyState === WebSocket.CONNECTING)) {
        try { sock.close(); } catch (_) {}
      }
    }
  }

  endSession() {
    this.audioCapture.stop();
    if (this._isStarting) {
      this._endRequested = true;
      if (this._ticketAbort) {
        try { this._ticketAbort.abort(); } catch (_) {}
      }
      return;
    }
    if (this.ws && this.ws.readyState === WebSocket.OPEN) {
      this.ws.send(JSON.stringify({ type: "voice_end" }));
      if (this.onEvent) this.onEvent({ type: "thinking" });
    } else if (this.ws && this.ws.readyState === WebSocket.CONNECTING) {
      this._endRequested = true;
    }
  }

  cancelSession() {
    this._cancelRequested = true;
    if (this._ticketAbort) {
      try { this._ticketAbort.abort(); } catch (_) {}
    }
    if (this.ws && this.ws.readyState === WebSocket.OPEN) {
      this.ws.send(JSON.stringify({ type: "voice_cancel" }));
    }
    this._isStarting = false;
    this.inSession = false;
    this.audioCapture.stop();
    this._closeSocket();
    if (this.onEvent) this.onEvent({ type: "done" });
  }
}

module.exports = DesktopVoiceClient;
