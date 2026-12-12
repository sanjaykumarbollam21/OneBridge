import asyncio
import logging
import time

import httpx

from hub.config import settings
from hub.voice.stt.base import STTProvider, normalize_language_hint, pcm_to_wav_bytes

logger = logging.getLogger(__name__)


class AssemblyAISTTProvider(STTProvider):
    """Async REST client for AssemblyAI speech-to-text transcription."""

    name = "assemblyai"

    def __init__(
        self,
        api_key: str | None = None,
        base_url: str = "https://api.assemblyai.com/v2",
        poll_interval_sec: float = 0.25,
        poll_timeout_sec: float = 15.0,
        transport: httpx.AsyncBaseTransport | None = None,
    ):
        self.api_key = settings.ASSEMBLYAI_API_KEY if api_key is None else api_key
        self.base_url = base_url.rstrip("/")
        self.poll_interval_sec = poll_interval_sec
        self.poll_timeout_sec = poll_timeout_sec
        self._transport = transport

    async def transcribe(
        self,
        pcm_bytes: bytes,
        sample_rate: int = 16000,
        language: str = "auto",
    ) -> str:
        if not self.api_key:
            raise ValueError("AssemblyAI API key is not configured for STT")

        norm_lang = normalize_language_hint(language)
        wav_bytes = pcm_to_wav_bytes(pcm_bytes, sample_rate=sample_rate)
        headers = {"authorization": self.api_key}

        client_kwargs: dict = {"timeout": 20.0}
        if self._transport is not None:
            client_kwargs["transport"] = self._transport

        async with httpx.AsyncClient(**client_kwargs) as client:
            upload_resp = await client.post(
                f"{self.base_url}/upload",
                headers=headers,
                content=wav_bytes,
            )
            if upload_resp.status_code != 200:
                raise RuntimeError(f"AssemblyAI upload error {upload_resp.status_code}")

            upload_url = upload_resp.json().get("upload_url")
            if not upload_url:
                raise RuntimeError("AssemblyAI upload returned no upload_url")

            transcript_payload: dict = {"audio_url": upload_url}
            if norm_lang == "auto":
                transcript_payload["language_detection"] = True
            else:
                transcript_payload["language_code"] = norm_lang

            create_resp = await client.post(
                f"{self.base_url}/transcript",
                headers=headers,
                json=transcript_payload,
            )
            if create_resp.status_code not in (200, 201):
                raise RuntimeError(f"AssemblyAI transcript error {create_resp.status_code}")

            transcript_id = create_resp.json().get("id")
            if not transcript_id:
                raise RuntimeError("AssemblyAI transcript returned no job id")

            deadline = time.monotonic() + self.poll_timeout_sec
            while True:
                poll_resp = await client.get(
                    f"{self.base_url}/transcript/{transcript_id}",
                    headers=headers,
                )
                if poll_resp.status_code != 200:
                    raise RuntimeError(f"AssemblyAI poll error {poll_resp.status_code}")

                payload = poll_resp.json()
                status = payload.get("status")
                if status == "completed":
                    return (payload.get("text") or "").strip()
                if status == "error":
                    raise RuntimeError("AssemblyAI transcription job failed")
                if time.monotonic() >= deadline:
                    raise TimeoutError("AssemblyAI transcription timed out")
                await asyncio.sleep(self.poll_interval_sec)
