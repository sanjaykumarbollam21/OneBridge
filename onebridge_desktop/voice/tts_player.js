/**
 * Desktop TTS audio player.
 * Supports streaming local 16kHz PCM chunks or Web Speech synthesis via renderer IPC.
 */

class TTSPlayer {
  constructor({ onSpeak = null, onPlayChunk = null, onPlaybackStateChange = null } = {}) {
    this.audioQueue = [];
    this.isPlaying = false;
    this.isSpeechActive = false;
    this.onSpeak = onSpeak;
    this.onPlayChunk = onPlayChunk;
    this._playbackListeners = [];
    if (typeof onPlaybackStateChange === "function") {
      this._playbackListeners.push(onPlaybackStateChange);
    }
    this._speechFallbackTimer = null;
    this._queueTimer = null;
    this._lastEmittedActive = false;
  }

  get isActivePlayback() {
    return this.isPlaying || this.isSpeechActive;
  }

  addPlaybackListener(listener) {
    if (typeof listener === "function") {
      this._playbackListeners.push(listener);
    }
  }

  _notifyPlaybackState() {
    const active = this.isActivePlayback;
    if (active === this._lastEmittedActive) return;
    this._lastEmittedActive = active;
    for (const listener of this._playbackListeners) {
      try {
        listener(active);
      } catch (_) {}
    }
  }

  setSpeechActive(active) {
    if (this._speechFallbackTimer) {
      clearTimeout(this._speechFallbackTimer);
      this._speechFallbackTimer = null;
    }
    this.isSpeechActive = !!active;
    this._notifyPlaybackState();
  }

  speak(text) {
    console.log("[TTSPlayer] Speaking response");
    this.setSpeechActive(true);
    const estMs = Math.min(12000, Math.max(1200, String(text || "").length * 75));
    this._speechFallbackTimer = setTimeout(() => {
      this.setSpeechActive(false);
    }, estMs);
    if (this._speechFallbackTimer.unref) {
      this._speechFallbackTimer.unref();
    }

    if (this.onSpeak) {
      this.onSpeak(text);
    } else if (typeof window !== "undefined" && window.speechSynthesis) {
      const utterance = new SpeechSynthesisUtterance(text);
      utterance.onend = () => this.setSpeechActive(false);
      utterance.onerror = () => this.setSpeechActive(false);
      window.speechSynthesis.speak(utterance);
    }
  }

  playAudioChunk(pcmChunk) {
    this.audioQueue.push(pcmChunk);
    if (!this.isPlaying) {
      this._playQueue();
    }
  }

  _playQueue() {
    if (this.audioQueue.length === 0) {
      this.isPlaying = false;
      this._notifyPlaybackState();
      return;
    }
    this.isPlaying = true;
    this._notifyPlaybackState();
    const chunk = this.audioQueue.shift();
    if (this.onPlayChunk && chunk) {
      this.onPlayChunk(chunk);
    }
    this._queueTimer = setTimeout(() => this._playQueue(), 30);
    if (this._queueTimer.unref) {
      this._queueTimer.unref();
    }
  }

  stop() {
    if (this._queueTimer) {
      clearTimeout(this._queueTimer);
      this._queueTimer = null;
    }
    this.audioQueue = [];
    this.isPlaying = false;
    this.setSpeechActive(false);
  }
}

module.exports = TTSPlayer;
