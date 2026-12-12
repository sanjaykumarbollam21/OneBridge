import logging

import httpx

from hub.config import settings
from hub.voice.stt.base import (
    STTProvider,
    build_stt_prompt,
    normalize_language_hint,
    pcm_to_wav_bytes,
)

logger = logging.getLogger(__name__)


class GroqSTTProvider(STTProvider):
    name = "groq"

    def __init__(
        self,
        api_key: str | None = None,
        model: str | None = None,
        transport: httpx.AsyncBaseTransport | None = None,
    ):
        self.api_key = settings.GROQ_API_KEY if api_key is None else api_key
        self.model = model or settings.GROQ_STT_MODEL or "whisper-large-v3-turbo"
        self.url = "https://api.groq.com/openai/v1/audio/transcriptions"
        self._transport = transport

    async def transcribe(
        self,
        pcm_bytes: bytes,
        sample_rate: int = 16000,
        language: str = "auto",
    ) -> str:
        if not self.api_key:
            raise ValueError("Groq API key is not configured for STT")

        norm_lang = normalize_language_hint(language)
        wav_bytes = pcm_to_wav_bytes(pcm_bytes, sample_rate=sample_rate)

        headers = {
            "Authorization": f"Bearer {self.api_key}",
        }
        files = {
            "file": ("audio.wav", wav_bytes, "audio/wav"),
        }
        data: dict[str, str] = {
            "model": self.model,
            "response_format": "json",
            "prompt": build_stt_prompt(norm_lang),
        }
        if norm_lang != "auto":
            data["language"] = norm_lang

        client_kwargs: dict = {"timeout": 12.0}
        if self._transport is not None:
            client_kwargs["transport"] = self._transport

        async with httpx.AsyncClient(**client_kwargs) as client:
            resp = await client.post(self.url, headers=headers, files=files, data=data)
            if resp.status_code != 200:
                raise RuntimeError(f"Groq STT error {resp.status_code}: {resp.text}")
            result = resp.json()
            return result.get("text", "").strip()
