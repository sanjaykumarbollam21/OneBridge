import io
import json
import wave

import httpx
import pytest

from hub.config import settings
from hub.voice.session import strip_wake_phrase
from hub.voice.stt import (
    SUPPORTED_LOCAL_WHISPER_MODELS,
    GeminiSTTProvider,
    LocalWhisperSTTProvider,
    normalize_language_hint,
    stt_orchestrator,
)
from hub.voice.stt.base import MockSTTProvider, STTProvider, pcm_to_wav_bytes
from hub.voice.stt.local_whisper import resolve_compute_type


def test_pcm_to_wav_bytes():
    raw_pcm = b"\x00\x00" * 1600  # 1600 samples = 0.1s at 16kHz
    wav_data = pcm_to_wav_bytes(raw_pcm, sample_rate=16000, num_channels=1, sampwidth=2)

    assert wav_data.startswith(b"RIFF")
    # Verify via python's wave module
    with wave.open(io.BytesIO(wav_data), "rb") as wf:
        assert wf.getnchannels() == 1
        assert wf.getsampwidth() == 2
        assert wf.getframerate() == 16000
        assert wf.getnframes() == 1600

@pytest.mark.asyncio
async def test_mock_stt_transcription():
    provider = MockSTTProvider(default_transcript="turn on flashlight")
    result = await provider.transcribe(b"\x00" * 3200)
    assert result == "turn on flashlight"

@pytest.mark.asyncio
async def test_stt_fallback_chain():
    class FailingSTT(STTProvider):
        name = "fail_stt"
        async def transcribe(self, pcm_bytes, sample_rate=16000):
            raise ConnectionError("Local STT unavailable")

    class FallbackSTT(STTProvider):
        name = "fallback_stt"
        async def transcribe(self, pcm_bytes, sample_rate=16000):
            return "Hey Beru, set volume to 40"

    providers = [FailingSTT(), FallbackSTT()]
    result = await stt_orchestrator.transcribe_with_fallback(
        pcm_bytes=b"\x00" * 1600,
        custom_providers=providers
    )
    assert result == "Hey Beru, set volume to 40"

def test_strip_wake_phrase():
    assert strip_wake_phrase("Hey Beru, lock my pc") == "lock my pc"
    assert strip_wake_phrase("hey beru lock my pc") == "lock my pc"
    assert strip_wake_phrase("Beru, turn on flashlight") == "turn on flashlight"
    assert strip_wake_phrase("Ok Beru set an alarm for 6 am") == "set an alarm for 6 am"
    assert strip_wake_phrase("lock my laptop") == "lock my laptop"


@pytest.mark.asyncio
async def test_gemini_stt_provider_missing_key():
    provider = GeminiSTTProvider(api_key="")
    with pytest.raises(ValueError, match="not configured"):
        await provider.transcribe(b"\x00" * 3200)


@pytest.mark.asyncio
async def test_gemini_stt_provider_transcribes_wav_with_language_hint():
    seen_payloads: list[dict] = []

    def handler(request: httpx.Request) -> httpx.Response:
        seen_payloads.append(json.loads(request.content.decode("utf-8")))
        return httpx.Response(
            200,
            json={"candidates": [{"content": {"parts": [{"text": "  Wi-Fi on chey  "}]}}]},
        )

    provider = GeminiSTTProvider(api_key="gem-test-key", transport=httpx.MockTransport(handler))
    out_te = await provider.transcribe(b"\x00" * 3200, language="te")
    assert out_te == "Wi-Fi on chey"
    parts = seen_payloads[-1]["contents"][0]["parts"]
    assert "Telugu or Tenglish" in parts[0]["text"]
    assert parts[1]["inlineData"]["mimeType"] == "audio/wav"

    out_auto = await provider.transcribe(b"\x00" * 3200, language="auto")
    assert out_auto == "Wi-Fi on chey"
    assert "English, Hindi, Hinglish, Telugu, or Tenglish" in seen_payloads[-1]["contents"][0]["parts"][0]["text"]


def test_stt_orchestrator_excludes_groq_and_assemblyai(monkeypatch):
    assert settings.DEFAULT_STT_PROVIDER == "local_whisper" or not hasattr(settings, "ASSEMBLYAI_API_KEY")
    assert not hasattr(settings, "ASSEMBLYAI_API_KEY")
    assert not hasattr(settings, "GROQ_STT_MODEL")

    monkeypatch.setattr(settings, "GEMINI_API_KEY", "")
    monkeypatch.setattr(settings, "DEFAULT_STT_PROVIDER", "local_whisper")
    assert [p.name for p in stt_orchestrator.get_providers()] == ["local_whisper"]

    # Legacy groq/assemblyai values must never invoke Groq or AssemblyAI STT
    for legacy in ("groq", "assemblyai"):
        monkeypatch.setattr(settings, "DEFAULT_STT_PROVIDER", legacy)
        assert [p.name for p in stt_orchestrator.get_providers()] == ["local_whisper"]

    monkeypatch.setattr(settings, "GEMINI_API_KEY", "gem-test")
    monkeypatch.setattr(settings, "DEFAULT_STT_PROVIDER", "local_whisper")
    assert [p.name for p in stt_orchestrator.get_providers()] == ["local_whisper", "gemini"]

    monkeypatch.setattr(settings, "DEFAULT_STT_PROVIDER", "gemini")
    assert [p.name for p in stt_orchestrator.get_providers()] == ["gemini", "local_whisper"]


def test_normalize_language_hint():
    assert normalize_language_hint("auto") == "auto"
    assert normalize_language_hint("en") == "en"
    assert normalize_language_hint("hi") == "hi"
    assert normalize_language_hint("te") == "te"
    assert normalize_language_hint("Telugu") == "te"
    assert normalize_language_hint("Tenglish") == "auto"
    assert normalize_language_hint("Hinglish") == "auto"
    assert normalize_language_hint(None) == "auto"
    assert normalize_language_hint("fr") == "auto"


@pytest.mark.asyncio
async def test_local_whisper_model_presets_and_language_forwarding():
    calls: list[dict] = []

    class FakeSegment:
        def __init__(self, text: str):
            self.text = text

    class FakeModel:
        def transcribe(self, audio_input, **kwargs):
            calls.append({"audio": audio_input, **kwargs})
            return [FakeSegment("Amma ki call chey")], None

    import numpy as np
    turbo = LocalWhisperSTTProvider()
    assert turbo.model_size == "large-v3-turbo"
    turbo._model = FakeModel()

    res_auto = await turbo.transcribe(b"\x00" * 3200, language="auto")
    assert res_auto == "Amma ki call chey"
    assert isinstance(calls[-1]["audio"], np.ndarray)
    assert calls[-1]["audio"].dtype == np.float32
    assert calls[-1]["language"] is None
    assert "Hey OneBridge" in calls[-1]["initial_prompt"]
    assert calls[-1]["condition_on_previous_text"] is False

    assert SUPPORTED_LOCAL_WHISPER_MODELS == ("large-v3-turbo", "large-v3", "medium")
    quality = LocalWhisperSTTProvider(model_size="quality")
    assert quality.model_size == "large-v3"
    quality._model = FakeModel()
    await quality.transcribe(b"\x00" * 3200, language="te")
    assert calls[-1]["language"] == "te"

    med = LocalWhisperSTTProvider(model_size="medium")
    assert med.model_size == "medium"
    med._model = FakeModel()
    await med.transcribe(b"\x00" * 3200, language="hi")
    assert calls[-1]["language"] == "hi"

    unknown_fallback = LocalWhisperSTTProvider(model_size="tiny-unsupported")
    assert unknown_fallback.model_size == "large-v3-turbo"


@pytest.mark.asyncio
async def test_stt_orchestrator_forwards_language_hint():
    mock = MockSTTProvider(default_transcript="Amma ki call chey")
    out = await stt_orchestrator.transcribe_with_fallback(
        pcm_bytes=b"\x00" * 3200,
        custom_providers=[mock],
        language="te",
    )
    assert out == "Amma ki call chey"
    assert mock.last_language == "te"


def test_local_whisper_resolve_compute_type_fallbacks():
    class FakeCT2:
        def __init__(self, supported):
            self._supported = supported

        def get_supported_compute_types(self, device: str):
            return self._supported

    assert resolve_compute_type("cpu", "int8", ctranslate2_module=FakeCT2({"int8", "float32"})) == "int8"
    assert resolve_compute_type("cuda", "float16", ctranslate2_module=FakeCT2({"int8", "float32"})) == "int8"
    assert resolve_compute_type("cpu", "int8", ctranslate2_module=FakeCT2({"float32"})) == "float32"


@pytest.mark.asyncio
async def test_gemini_stt_error_paths_and_empty_audio():
    empty_prov = GeminiSTTProvider(api_key="gem-key")
    assert await empty_prov.transcribe(b"") == ""

    def err_handler(status_code: int):
        return lambda _req: httpx.Response(status_code, json={"error": {"message": "fail"}})

    with pytest.raises(PermissionError, match="auth error 401"):
        await GeminiSTTProvider(api_key="bad", transport=httpx.MockTransport(err_handler(401))).transcribe(b"\x01\x00" * 1600)

    with pytest.raises(RuntimeError, match="rate limit 429"):
        await GeminiSTTProvider(api_key="k", transport=httpx.MockTransport(err_handler(429))).transcribe(b"\x01\x00" * 1600)

    def timeout_handler(_req):
        raise httpx.ReadTimeout("slow")

    with pytest.raises(TimeoutError, match="timed out"):
        await GeminiSTTProvider(api_key="k", transport=httpx.MockTransport(timeout_handler)).transcribe(b"\x01\x00" * 1600)

    def net_handler(_req):
        raise httpx.ConnectError("offline")

    with pytest.raises(ConnectionError, match="network error"):
        await GeminiSTTProvider(api_key="k", transport=httpx.MockTransport(net_handler)).transcribe(b"\x01\x00" * 1600)


@pytest.mark.asyncio
async def test_gemini_stt_404_model_fallback_and_missing_local_whisper_graceful(monkeypatch):
    # Configured/retired model 404 falls back cleanly to live Gemini Flash candidate
    requested_urls: list[str] = []

    def fallback_handler(request: httpx.Request) -> httpx.Response:
        requested_urls.append(str(request.url))
        if "gemini-2.5-flash" in str(request.url):
            return httpx.Response(404, json={"error": {"message": "retired"}})
        return httpx.Response(
            200,
            json={"candidates": [{"content": {"parts": [{"text": "lock my pc"}]}}]},
        )

    gem_fallback = GeminiSTTProvider(
        api_key="gem-key",
        model="gemini-2.5-flash",
        transport=httpx.MockTransport(fallback_handler),
    )
    out = await gem_fallback.transcribe(b"\x01\x00" * 1600)
    assert out == "lock my pc"
    assert len(requested_urls) == 2
    assert "gemini-2.5-flash" in requested_urls[0]
    assert "gemini-3.5-flash-lite" in requested_urls[1]

    # When all candidate models return 404 -> LookupError
    all_404 = GeminiSTTProvider(
        api_key="gem-key",
        model="gemini-2.5-flash",
        transport=httpx.MockTransport(lambda _r: httpx.Response(404, json={"error": {"message": "missing"}})),
    )
    with pytest.raises(LookupError, match="model unavailable"):
        await all_404.transcribe(b"\x01\x00" * 1600)

    # Missing faster-whisper skips without tripping breaker and falls back to Gemini
    local_prov = LocalWhisperSTTProvider()
    monkeypatch.setattr(local_prov, "is_available", lambda: False)
    res = await stt_orchestrator.transcribe_with_fallback(
        pcm_bytes=b"\x01\x00" * 1600,
        custom_providers=[local_prov, gem_fallback],
    )
    assert res == "lock my pc"

    # Missing faster-whisper preserves downstream Gemini PermissionError cleanly
    bad_auth_gem = GeminiSTTProvider(
        api_key="bad-key",
        model="gemini-3.5-flash-lite",
        transport=httpx.MockTransport(lambda _r: httpx.Response(403, json={"error": {"message": "forbidden"}})),
    )
    with pytest.raises(PermissionError, match="auth error 403"):
        await stt_orchestrator.transcribe_with_fallback(
            pcm_bytes=b"\x01\x00" * 1600,
            custom_providers=[local_prov, bad_auth_gem],
        )


def test_local_whisper_pcm16_conversion_edge_cases():
    import numpy as np

    from hub.voice.stt.local_whisper import pcm16_to_float32_16k

    # Empty input returns empty float32 array
    empty_arr = pcm16_to_float32_16k(b"", sample_rate=16000)
    assert empty_arr.dtype == np.float32
    assert empty_arr.size == 0

    # Odd-byte input ignores trailing partial byte cleanly
    odd_arr = pcm16_to_float32_16k(b"\x00\x40\x7f", sample_rate=16000)
    assert odd_arr.dtype == np.float32
    assert len(odd_arr) == 1
    assert np.isclose(odd_arr[0], 0.5, atol=1e-4)

    # 16 kHz standard conversion preserves amplitude and dtype
    arr = pcm16_to_float32_16k(b"\x00\x40\x00\xc0", sample_rate=16000)
    assert arr.dtype == np.float32
    assert len(arr) == 2
    assert np.isclose(arr[0], 0.5, atol=1e-4)
    assert np.isclose(arr[1], -0.5, atol=1e-4)

    # 48 kHz -> 16 kHz downsampling produces 1/3 sample count with expected float32 dtype
    samples_48k = (0.5 * 32767 * np.sin(2 * np.pi * 440.0 * np.linspace(0.0, 0.1, 4800, endpoint=False))).astype(np.int16)
    resampled = pcm16_to_float32_16k(samples_48k.tobytes(), sample_rate=48000)
    assert resampled.dtype == np.float32
    assert len(resampled) == 1600


def test_local_whisper_orchestrator_caching_invalidation_and_fallback(monkeypatch):
    from hub.voice.stt import STTOrchestrator

    orch = STTOrchestrator()
    monkeypatch.setattr(settings, "DEFAULT_STT_PROVIDER", "local_whisper")
    monkeypatch.setattr(settings, "LOCAL_WHISPER_MODEL", "large-v3-turbo")
    monkeypatch.setattr(settings, "LOCAL_WHISPER_DEVICE", "cpu")
    monkeypatch.setattr(settings, "LOCAL_WHISPER_COMPUTE_TYPE", "int8")

    # 1. Same config reuses cached provider
    first = orch.get_providers()[0]
    second = orch.get_providers()[0]
    assert first is second
    assert first._requested_compute_type == "int8"

    # 2. Changing model invalidates cache
    monkeypatch.setattr(settings, "LOCAL_WHISPER_MODEL", "medium")
    after_model = orch.get_providers()[0]
    assert after_model is not first
    assert after_model.model_size == "medium"

    # 3. Changing device invalidates cache
    monkeypatch.setattr(settings, "LOCAL_WHISPER_DEVICE", "cuda")
    after_device = orch.get_providers()[0]
    assert after_device is not after_model
    assert after_device.device == "cuda"

    # 4. Changing requested compute type invalidates cache
    monkeypatch.setattr(settings, "LOCAL_WHISPER_DEVICE", "cpu")
    monkeypatch.setattr(settings, "LOCAL_WHISPER_COMPUTE_TYPE", "float16")
    after_compute = orch.get_providers()[0]
    assert after_compute is not after_device
    assert after_compute._requested_compute_type == "float16"

    # 5. Runtime compute_type fallback mutation must NOT repeatedly invalidate cache
    after_compute.compute_type = "int8"
    after_fallback = orch.get_providers()[0]
    assert after_fallback is after_compute
    assert after_fallback.compute_type == "int8"
