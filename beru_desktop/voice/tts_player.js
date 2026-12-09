/**
 * Desktop TTS audio player.
 * Supports streaming local 16kHz PCM chunks or Web Speech synthesis via renderer IPC.
 */

class TTSPlayer {
  constructor({ onSpeak = null, onPlayChunk = null } = {}) {
    this.audioQueue = [];
    this.isPlaying = false;
    this.onSpeak = onSpeak;
    this.onPlayChunk = onPlayChunk;
  }

  speak(text) {
    console.log(`[TTSPlayer] Speaking (${String(text || "").length} chars)`);
    if (this.onSpeak) {
      this.onSpeak(text);
    } else if (typeof window !== "undefined" && window.speechSynthesis) {
      const utterance = new SpeechSynthesisUtterance(text);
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
      return;
    }
    this.isPlaying = true;
    const chunk = this.audioQueue.shift();
    if (this.onPlayChunk && chunk) {
      this.onPlayChunk(chunk);
    }
    setTimeout(() => this._playQueue(), 30);
  }

  stop() {
    this.audioQueue = [];
    this.isPlaying = false;
  }
}

module.exports = TTSPlayer;
