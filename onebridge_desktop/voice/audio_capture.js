/**
 * Audio capture module for desktop microphone input.
 * Formats: 16 kHz, 16-bit, mono PCM.
 */

const { EventEmitter } = require("events");

class AudioCapture extends EventEmitter {
  constructor(sampleRate = 16000) {
    super();
    this.sampleRate = sampleRate;
    this.isCapturing = false;
  }

  start() {
    if (this.isCapturing) return;
    this.isCapturing = true;
    console.log("[AudioCapture] Capturing 16kHz mono PCM audio...");
    this.emit("started");
  }

  pushChunk(pcmBuffer) {
    if (this.isCapturing) {
      this.emit("data", pcmBuffer);
    }
  }

  stop() {
    const wasCapturing = this.isCapturing;
    this.isCapturing = false;
    if (wasCapturing) {
      console.log("[AudioCapture] Stopped audio capture.");
    }
    this.emit("stopped");
  }
}

module.exports = AudioCapture;
