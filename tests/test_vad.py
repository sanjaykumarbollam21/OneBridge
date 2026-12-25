import sys
import types

import numpy as np
import pytest

from hub.voice.vad import VADDetector


class _ScalarProb:
    def __init__(self, value: float):
        self._value = value

    def item(self) -> float:
        return self._value


class _DeterministicSileroModel:
    """Deterministic Silero-compatible 512-sample window scorer for tests."""

    def __init__(self, rms_threshold: float = 0.02, high_prob: float = 0.9, low_prob: float = 0.01):
        self.rms_threshold = rms_threshold
        self.high_prob = high_prob
        self.low_prob = low_prob
        self.calls: list[tuple[int, int]] = []
        self.reset_calls = 0

    def __call__(self, window, sample_rate: int):
        arr = window.detach().cpu().numpy() if hasattr(window, "detach") else np.asarray(window)
        self.calls.append((int(arr.shape[0]), int(sample_rate)))
        rms = float(np.sqrt(np.mean(arr ** 2))) if arr.size else 0.0
        return _ScalarProb(self.high_prob if rms >= self.rms_threshold else self.low_prob)

    def reset_states(self):
        self.reset_calls += 1


def _configure_vad_backend(vad: VADDetector, backend: str, monkeypatch):
    if backend == "rms_fallback":
        vad.model = None
        return None
    if "torch" not in sys.modules:
        try:
            import torch  # noqa: F401
        except ImportError:
            fake_torch = types.SimpleNamespace(from_numpy=staticmethod(lambda arr: arr))
            monkeypatch.setitem(sys.modules, "torch", fake_torch)
    fake_model = _DeterministicSileroModel()
    vad.model = fake_model
    return fake_model


def generate_pcm_sine(freq=440.0, duration_sec=0.1, sample_rate=16000, amplitude=0.5) -> bytes:
    """Generate audible sine wave as 16kHz 16-bit mono PCM."""
    t = np.linspace(0, duration_sec, int(sample_rate * duration_sec), endpoint=False)
    samples = (amplitude * np.sin(2 * np.pi * freq * t) * 32767).astype(np.int16)
    return samples.tobytes()

def generate_pcm_silence(duration_sec=0.1, sample_rate=16000) -> bytes:
    """Generate digital silence (zeros) PCM."""
    num_samples = int(sample_rate * duration_sec)
    return b"\x00\x00" * num_samples

def test_vad_initialization_and_reset(monkeypatch):
    vad = VADDetector(silence_timeout_ms=500, initial_timeout_sec=2.0, hard_cap_sec=5.0)
    fake_model = _configure_vad_backend(vad, "silero_model", monkeypatch)
    assert vad.has_speech is False
    assert vad.audio_buffer == b""

    # Process some audio then reset
    vad.process_frame(generate_pcm_silence(0.05))
    assert len(vad.get_audio_bytes()) > 0
    vad.reset()
    assert vad.has_speech is False
    assert len(vad.get_audio_bytes()) == 0
    assert fake_model.reset_calls >= 1


@pytest.mark.parametrize("backend", ["rms_fallback", "silero_model"])
def test_vad_speech_and_endpoint_detection(backend, monkeypatch):
    # 200ms silence timeout for fast testing
    vad = VADDetector(silence_timeout_ms=200, initial_timeout_sec=3.0, hard_cap_sec=5.0)
    fake_model = _configure_vad_backend(vad, backend, monkeypatch)

    # 1. Feed speech (loud sine wave)
    status, prob = vad.process_frame(generate_pcm_sine(freq=500, duration_sec=0.1, amplitude=0.8))
    assert vad.has_speech is True
    assert status == "listening"
    if fake_model is not None:
        assert fake_model.calls and all(size == 512 and sr == 16000 for size, sr in fake_model.calls)

    # 2. Feed silence beyond 200ms (up to 3x150ms to allow 512-sample Silero window tail carry-over)
    for _ in range(3):
        status, prob = vad.process_frame(generate_pcm_silence(duration_sec=0.15))
        if status == "endpoint_detected":
            break
    assert status == "endpoint_detected"

def test_vad_no_speech_timeout():
    # 0.2s initial timeout for test
    vad = VADDetector(initial_timeout_sec=0.2, hard_cap_sec=5.0)
    import time
    time.sleep(0.25)
    status, _ = vad.process_frame(generate_pcm_silence(duration_sec=0.05))
    assert status == "no_speech"

def test_vad_hard_cap_timeout():
    # 0.2s hard cap for test
    vad = VADDetector(hard_cap_sec=0.2)
    import time
    time.sleep(0.25)
    status, _ = vad.process_frame(generate_pcm_sine(duration_sec=0.05))
    assert status == "hard_cap"


@pytest.mark.parametrize("backend", ["rms_fallback", "silero_model"])
def test_vad_ignores_dc_offset_hum(backend, monkeypatch):
    vad = VADDetector(silence_timeout_ms=200, initial_timeout_sec=3.0, hard_cap_sec=5.0)
    _configure_vad_backend(vad, backend, monkeypatch)
    # Constant +0.15 DC bias (0.15 * 32767) has zero AC speech and must not trigger speech
    dc_samples = np.full(1024, int(0.15 * 32767), dtype=np.int16)
    status, _ = vad.process_frame(dc_samples.tobytes())
    assert status == "listening"
    assert vad.has_speech is False


@pytest.mark.parametrize("backend", ["rms_fallback", "silero_model"])
def test_vad_preserves_mid_command_pauses_before_endpoint(backend, monkeypatch):
    vad = VADDetector(initial_timeout_sec=6.0, hard_cap_sec=25.0)
    _configure_vad_backend(vad, backend, monkeypatch)
    # First clause (~400ms)
    for _ in range(4):
        st, _ = vad.process_frame(generate_pcm_sine(freq=450, duration_sec=0.1, amplitude=0.05))
        assert st == "listening"

    # Mid-command pause (~1000ms) must NOT cut off the command
    for _ in range(10):
        st, _ = vad.process_frame(generate_pcm_silence(duration_sec=0.1))
        assert st == "listening"

    # Second clause resumes and resets silence timer
    st, _ = vad.process_frame(generate_pcm_sine(freq=450, duration_sec=0.2, amplitude=0.05))
    assert st == "listening"

    # Final sustained silence (>1500ms) ends the utterance cleanly
    final_status = "listening"
    for _ in range(17):
        final_status, _ = vad.process_frame(generate_pcm_silence(duration_sec=0.1))
        if final_status == "endpoint_detected":
            break
    assert final_status == "endpoint_detected"


def test_vad_silero_tail_buffering_and_threshold(monkeypatch):
    vad = VADDetector(speech_threshold=0.35, silence_timeout_ms=200, initial_timeout_sec=3.0, hard_cap_sec=5.0)
    fake_model = _configure_vad_backend(vad, "silero_model", monkeypatch)

    # Chunk < 512 samples (300 samples) stays buffered in _silero_tail until 512 samples accumulate
    assert vad.is_speech_chunk(generate_pcm_sine(freq=500, duration_sec=300 / 16000, amplitude=0.8)) is False
    assert len(fake_model.calls) == 0
    assert len(vad._silero_tail) == 300

    # Second 300-sample chunk completes one 512-sample Silero window and leaves 88 samples buffered
    assert vad.is_speech_chunk(generate_pcm_sine(freq=500, duration_sec=300 / 16000, amplitude=0.8)) is True
    assert len(fake_model.calls) == 1
    assert fake_model.calls[0] == (512, 16000)
    assert len(vad._silero_tail) == 88

    # Threshold boundary: 0.34 < 0.35 (non-speech), 0.35 >= 0.35 (speech)
    fake_model.high_prob = 0.34
    vad.reset()
    assert vad.is_speech_chunk(generate_pcm_sine(freq=500, duration_sec=0.05, amplitude=0.8)) is False
    fake_model.high_prob = 0.35
    vad.reset()
    assert vad.is_speech_chunk(generate_pcm_sine(freq=500, duration_sec=0.05, amplitude=0.8)) is True
