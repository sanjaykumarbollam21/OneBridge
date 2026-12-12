import numpy as np

from hub.voice.vad import VADDetector


def generate_pcm_sine(freq=440.0, duration_sec=0.1, sample_rate=16000, amplitude=0.5) -> bytes:
    """Generate audible sine wave as 16kHz 16-bit mono PCM."""
    t = np.linspace(0, duration_sec, int(sample_rate * duration_sec), endpoint=False)
    samples = (amplitude * np.sin(2 * np.pi * freq * t) * 32767).astype(np.int16)
    return samples.tobytes()

def generate_pcm_silence(duration_sec=0.1, sample_rate=16000) -> bytes:
    """Generate digital silence (zeros) PCM."""
    num_samples = int(sample_rate * duration_sec)
    return b"\x00\x00" * num_samples

def test_vad_initialization_and_reset():
    vad = VADDetector(silence_timeout_ms=500, initial_timeout_sec=2.0, hard_cap_sec=5.0)
    assert vad.has_speech is False
    assert vad.audio_buffer == b""

    # Process some audio then reset
    vad.process_frame(generate_pcm_silence(0.05))
    assert len(vad.get_audio_bytes()) > 0
    vad.reset()
    assert vad.has_speech is False
    assert len(vad.get_audio_bytes()) == 0

def test_vad_speech_and_endpoint_detection():
    # 200ms silence timeout for fast testing
    vad = VADDetector(silence_timeout_ms=200, initial_timeout_sec=3.0, hard_cap_sec=5.0)

    # 1. Feed speech (loud sine wave)
    status, prob = vad.process_frame(generate_pcm_sine(freq=500, duration_sec=0.1, amplitude=0.8))
    assert vad.has_speech is True
    assert status == "listening"

    # 2. Feed silence beyond 200ms
    status, prob = vad.process_frame(generate_pcm_silence(duration_sec=0.15))
    if status != "endpoint_detected":
        status, prob = vad.process_frame(generate_pcm_silence(duration_sec=0.15))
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


def test_vad_ignores_dc_offset_hum():
    vad = VADDetector(silence_timeout_ms=200, initial_timeout_sec=3.0, hard_cap_sec=5.0)
    # Constant +0.15 DC bias (0.15 * 32767) has zero AC speech and must not trigger speech
    dc_samples = np.full(1024, int(0.15 * 32767), dtype=np.int16)
    status, _ = vad.process_frame(dc_samples.tobytes())
    assert status == "listening"
    assert vad.has_speech is False


def test_vad_preserves_mid_command_pauses_before_endpoint():
    vad = VADDetector(initial_timeout_sec=6.0, hard_cap_sec=25.0)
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
