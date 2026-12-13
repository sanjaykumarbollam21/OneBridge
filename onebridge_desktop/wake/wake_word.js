/**
 * Optional On-Device Wake Word Detector for Electron Desktop.
 * Off by default; global hotkey remains the primary desktop trigger.
 */

const EventEmitter = require("events");

class DesktopWakeWordDetector extends EventEmitter {
  constructor(options = {}) {
    super();
    this.enabled = options.enabled || false;
    this.isListening = false;
    this.confidenceThreshold = options.confidenceThreshold || 0.65;
    this.detectorFn = options.detectorFn || null;
    this.onDetected = options.onDetected || null;
    this.noiseFloor = options.initialNoiseFloor ?? 0.012;
    this.noiseMultiplier = options.noiseMultiplier ?? 2.8;
    this.minRmsThreshold = options.minRmsThreshold ?? 0.025;
    this.preRollMaxBytes = options.preRollMaxBytes ?? 12800; // ~400ms @ 16kHz 16-bit mono
    this._now = options.nowFn || (() => Date.now());
    this._preRollChunks = [];
    this._preRollByteLen = 0;
    this._playbackActive = false;
    this._duckUntilMs = 0;
    if (this.onDetected) {
      this.on("wake", this.onDetected);
    }
  }

  setEnabled(val) {
    this.enabled = !!val;
    if (this.enabled && !this.isListening) {
      this.start();
    } else if (!this.enabled && this.isListening) {
      this.stop();
    }
  }

  start() {
    if (!this.enabled) return;
    this.isListening = true;
  }

  stop() {
    this.isListening = false;
    this.clearPreRoll();
  }

  clearPreRoll() {
    this._preRollChunks = [];
    this._preRollByteLen = 0;
  }

  getPreRollBuffer() {
    if (this._preRollChunks.length === 0) return Buffer.alloc(0);
    return Buffer.concat(this._preRollChunks);
  }

  setPlaybackActive(active, cooldownMs = 600) {
    this._playbackActive = !!active;
    if (this._playbackActive) {
      this.clearPreRoll();
    } else if (cooldownMs > 0) {
      this._duckUntilMs = this._now() + cooldownMs;
      this.clearPreRoll();
    }
  }

  isDucked() {
    return this._playbackActive || this._now() < this._duckUntilMs;
  }

  /**
   * Tracks adaptive noise floor + pre-roll buffer, ducks during TTS playback,
   * and scores 16-bit PCM chunks with detectorFn.
   */
  processAudioChunk(chunk) {
    if (!this.enabled || !this.isListening || !chunk || chunk.length < 2) return null;
    if (this.isDucked()) return null;

    const sampleCount = Math.floor(chunk.length / 2);
    let sumSq = 0;
    for (let i = 0; i < sampleCount * 2; i += 2) {
      const sample = chunk.readInt16LE(i) / 32768.0;
      sumSq += sample * sample;
    }
    const rms = Math.sqrt(sumSq / Math.max(1, sampleCount));
    const signalLevel = Math.min(1.0, rms * 3.0);

    const copy = Buffer.from(chunk);
    this._preRollChunks.push(copy);
    this._preRollByteLen += copy.length;
    while (this._preRollByteLen > this.preRollMaxBytes && this._preRollChunks.length > 1) {
      const dropped = this._preRollChunks.shift();
      this._preRollByteLen -= dropped.length;
    }

    const speechGate = Math.max(this.minRmsThreshold, this.noiseFloor * this.noiseMultiplier);
    if (rms < speechGate) {
      this.noiseFloor = this.noiseFloor * 0.98 + rms * 0.02;
    }

    if (typeof this.detectorFn === "function") {
      const detectorScore = Number(
        this.detectorFn(chunk, signalLevel, { rms, noiseFloor: this.noiseFloor, speechGate }) || 0
      );
      if (detectorScore >= this.confidenceThreshold) {
        const preRollAudio = this.getPreRollBuffer();
        this.clearPreRoll();
        const event = { detectorScore, signalLevel, preRollAudio, noiseFloor: this.noiseFloor };
        this.emit("wake", event);
        return event;
      }
    }
    return null;
  }
}

module.exports = { DesktopWakeWordDetector };
