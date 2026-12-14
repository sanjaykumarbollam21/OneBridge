import logging
import struct
import time

import numpy as np

from hub.config import settings

logger = logging.getLogger(__name__)

class VADDetector:
    def __init__(
        self,
        sample_rate: int = settings.SAMPLE_RATE,
        speech_threshold: float = 0.35,
        silence_timeout_ms: int = settings.VAD_SILENCE_TIMEOUT_MS,
        initial_timeout_sec: float = settings.VAD_INITIAL_SPEECH_TIMEOUT_SEC,
        hard_cap_sec: float = settings.VOICE_HARD_CAP_SEC
    ):
        self.sample_rate = sample_rate
        self.speech_threshold = speech_threshold
        self.silence_timeout_ms = silence_timeout_ms
        self.initial_timeout_sec = initial_timeout_sec
        self.hard_cap_sec = hard_cap_sec

        self.model = None
        self._init_model()

        self.reset()

    def _init_model(self):
        try:
            import silero_vad
            self.model = silero_vad.load_silero_vad()
            logger.info("Silero VAD model loaded successfully.")
        except Exception as e:
            logger.warning(f"Could not load Silero VAD model ({e}); falling back to energy VAD.")
            self.model = None

    def reset(self):
        self.start_time = time.time()
        self.has_speech = False
        self.speech_start_time = None
        self.silence_start_time = None
        self.consecutive_silence_ms = 0.0
        self.active_speech_ms = 0.0
        self._noise_floor = 0.006
        self.audio_buffer = bytearray()
        self._silero_tail = np.empty(0, dtype=np.float32)
        if self.model and hasattr(self.model, "reset_states"):
            try:
                self.model.reset_states()
            except Exception:
                pass

    def _calculate_energy(self, pcm_chunk: bytes) -> float:
        count = len(pcm_chunk) // 2
        if count <= 0:
            return 0.0
        shorts = struct.unpack(f"<{count}h", pcm_chunk[: count * 2])
        samples = np.array(shorts, dtype=np.float32) / 32768.0
        # Remove DC offset so laptop/phone mic electrical bias does not look like continuous speech
        samples = samples - float(np.mean(samples))
        return float(np.sqrt(np.mean(samples ** 2)))

    def is_speech_chunk(self, pcm_chunk: bytes) -> bool:
        count = len(pcm_chunk) // 2
        if count < 32:
            return False

        energy = self._calculate_energy(pcm_chunk)

        if self.model is not None:
            try:
                import torch
                shorts = struct.unpack(f"<{count}h", pcm_chunk[: count * 2])
                samples = np.array(shorts, dtype=np.float32) / 32768.0
                samples = samples - float(np.mean(samples))
                combined = np.concatenate([self._silero_tail, samples])

                detected = False
                offset = 0
                while offset + 512 <= len(combined):
                    window = torch.from_numpy(combined[offset : offset + 512])
                    speech_prob = float(self.model(window, self.sample_rate).item())
                    if speech_prob >= self.speech_threshold:
                        detected = True
                    offset += 512
                self._silero_tail = combined[offset:]
                return bool(detected)
            except Exception:
                pass

        # Fallback adaptive energy calculation (AC RMS after DC removal)
        threshold = max(0.014, self._noise_floor * 2.2)
        if energy >= threshold:
            return True
        if not self.has_speech and energy > 0.0:
            self._noise_floor = max(0.004, min(0.035, self._noise_floor * 0.9 + energy * 0.1))
        return False


    def process_frame(self, pcm_frame: bytes) -> tuple[str, float]:
        """
        Process a chunk of 16-bit 16kHz PCM audio.
        Returns (status, speech_prob_or_energy)
        Statuses:
          - "listening": still collecting audio
          - "endpoint_detected": speech detected followed by ~800ms silence
          - "no_speech": 5s passed with no speech detected
          - "hard_cap": 15s maximum duration reached
        """
        self.audio_buffer.extend(pcm_frame)
        now = time.time()
        elapsed = now - self.start_time

        # 1. Hard cap reached
        if elapsed >= self.hard_cap_sec:
            return "hard_cap", 0.0

        # Calculate chunk duration in ms
        frame_duration_ms = (len(pcm_frame) / (2 * self.sample_rate)) * 1000.0
        is_speech = self.is_speech_chunk(pcm_frame)

        if is_speech:
            if not self.has_speech:
                self.has_speech = True
                self.speech_start_time = now
            self.active_speech_ms += frame_duration_ms
            self.consecutive_silence_ms = 0.0
            self.silence_start_time = None
        else:
            if self.has_speech:
                self.consecutive_silence_ms += frame_duration_ms
                onset_grace = 500.0 if (self.silence_timeout_ms >= 800 and self.active_speech_ms < 300.0) else 0.0
                effective_timeout_ms = self.silence_timeout_ms + onset_grace

                # 2. Endpoint detected: speech followed by sustained silence
                if self.consecutive_silence_ms >= effective_timeout_ms:
                    return "endpoint_detected", 0.0
            else:
                # 3. No speech detected within initial timeout
                if elapsed >= self.initial_timeout_sec:
                    return "no_speech", 0.0

        return "listening", 1.0 if is_speech else 0.0

    def get_audio_bytes(self) -> bytes:
        return bytes(self.audio_buffer)
