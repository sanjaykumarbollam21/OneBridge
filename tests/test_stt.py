import io
import json
import wave

import httpx
import pytest

from hub.config import settings
from hub.voice.session import strip_wake_phrase
from hub.voice.stt import AssemblyAISTTProvider, stt_orchestrator
from hub.voice.stt.base import MockSTTProvider, STTProvider, pcm_to_wav_bytes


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
            raise ConnectionError("Groq Whisper API unreachable")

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
async def test_assemblyai_stt_provider_missing_key():
    provider = AssemblyAISTTProvider(api_key="")
    with pytest.raises(ValueError, match="not configured"):
        await provider.transcribe(b"\x00" * 3200)


@pytest.mark.asyncio
async def test_assemblyai_stt_provider_upload_and_poll():
    poll_calls = 0

    def handler(request: httpx.Request) -> httpx.Response:
        nonlocal poll_calls
        assert request.headers.get("authorization") == "test-aai-key"
        if request.url.path == "/v2/upload":
            assert request.content.startswith(b"RIFF")
            return httpx.Response(200, json={"upload_url": "https://cdn.assemblyai.com/test.wav"})
        if request.url.path == "/v2/transcript" and request.method == "POST":
            body = json.loads(request.content.decode("utf-8"))
            assert body["audio_url"] == "https://cdn.assemblyai.com/test.wav"
            return httpx.Response(200, json={"id": "tr-123", "status": "queued"})
        if request.url.path == "/v2/transcript/tr-123" and request.method == "GET":
            poll_calls += 1
            if poll_calls == 1:
                return httpx.Response(200, json={"id": "tr-123", "status": "processing"})
            return httpx.Response(200, json={"id": "tr-123", "status": "completed", "text": "  Open WhatsApp  "})
        return httpx.Response(404)

    provider = AssemblyAISTTProvider(
        api_key="test-aai-key",
        poll_interval_sec=0.0,
        poll_timeout_sec=2.0,
        transport=httpx.MockTransport(handler),
    )
    out = await provider.transcribe(b"\x00" * 3200)
    assert out == "Open WhatsApp"
    assert poll_calls == 2


def test_stt_orchestrator_orders_assemblyai(monkeypatch):
    monkeypatch.setattr(settings, "ASSEMBLYAI_API_KEY", "aai-key")
    monkeypatch.setattr(settings, "DEFAULT_STT_PROVIDER", "groq")
    names_groq_first = [p.name for p in stt_orchestrator.get_providers()]
    assert names_groq_first == ["groq", "assemblyai", "local_whisper"]

    monkeypatch.setattr(settings, "DEFAULT_STT_PROVIDER", "assemblyai")
    names_aai_first = [p.name for p in stt_orchestrator.get_providers()]
    assert names_aai_first == ["assemblyai", "groq", "local_whisper"]

    monkeypatch.setattr(settings, "ASSEMBLYAI_API_KEY", "")
    monkeypatch.setattr(settings, "DEFAULT_STT_PROVIDER", "groq")
    names_no_aai = [p.name for p in stt_orchestrator.get_providers()]
    assert names_no_aai == ["groq", "local_whisper"]
