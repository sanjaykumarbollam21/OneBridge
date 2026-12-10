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
  }

  /**
   * Computes RMS signal level of 16-bit PCM buffer and runs pluggable detectorFn.
   */
  processAudioChunk(chunk) {
    if (!this.enabled || !this.isListening || !chunk || chunk.length < 2) return null;

    const sampleCount = Math.floor(chunk.length / 2);
    let sumSq = 0;
    for (let i = 0; i < sampleCount * 2; i += 2) {
      const sample = chunk.readInt16LE(i) / 32768.0;
      sumSq += sample * sample;
    }
    const rms = Math.sqrt(sumSq / Math.max(1, sampleCount));
    const signalLevel = Math.min(1.0, rms * 3.0);

    if (typeof this.detectorFn === "function") {
      const detectorScore = Number(this.detectorFn(chunk, signalLevel) || 0);
      if (detectorScore >= this.confidenceThreshold) {
        const event = { detectorScore, signalLevel };
        this.emit("wake", event);
        return event;
      }
    }
    return null;
  }
}

module.exports = { DesktopWakeWordDetector };
