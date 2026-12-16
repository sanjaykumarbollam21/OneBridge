import base64
import logging

import httpx

from hub.config import settings
from hub.security.redaction import redact_outbound_text
from hub.voice.stt.base import (
    STTProvider,
    build_stt_prompt,
    normalize_language_hint,
    pcm_to_wav_bytes,
)

logger = logging.getLogger(__name__)

_LANG_LABELS = {
    "auto": "English, Hindi, Hinglish, Telugu, or Tenglish",
    "en": "English",
    "hi": "Hindi or Hinglish",
    "te": "Telugu or Tenglish",
}


class GeminiSTTProvider(STTProvider):
    """Gemini audio-to-text transcription fallback without Groq or AssemblyAI."""

    name = "gemini"
    is_cloud = True
    FALLBACK_MODELS: tuple[str, ...] = ("gemini-3.5-flash-lite", "gemini-flash-latest")

    def __init__(
        self,
        api_key: str | None = None,
        model: str | None = None,
        transport: httpx.AsyncBaseTransport | None = None,
    ):
        self.api_key = settings.GEMINI_API_KEY if api_key is None else api_key
        self.model = (model or settings.GEMINI_STT_MODEL or "gemini-3.5-flash-lite").strip()
        self._transport = transport

    def _candidate_models(self) -> list[str]:
        seen: list[str] = []
        for cand in (self.model, *self.FALLBACK_MODELS):
            clean = (cand or "").strip()
            if clean and clean not in seen:
                seen.append(clean)
        return seen

    async def transcribe(
        self,
        pcm_bytes: bytes,
        sample_rate: int = 16000,
        language: str = "auto",
        prompt: str | None = None,
    ) -> str:
        if not self.api_key:
            raise ValueError("Gemini API key is not configured for STT")
        if not pcm_bytes:
            return ""

        norm_lang = normalize_language_hint(language)
        wav_bytes = pcm_to_wav_bytes(pcm_bytes, sample_rate=sample_rate)
        audio_b64 = base64.b64encode(wav_bytes).decode("ascii")
        lang_hint = _LANG_LABELS.get(norm_lang, _LANG_LABELS["auto"])
        vocab_hint = redact_outbound_text(prompt if prompt is not None else build_stt_prompt(norm_lang))

        prompt_str = redact_outbound_text(
            f"Transcribe the user's spoken command in this audio ({lang_hint}). "
            "Output ONLY the exact verbatim transcript text with no explanation, quotes, or markdown. "
            "If there is only silence or background noise, return an empty string. "
            f"Vocabulary hints: {vocab_hint}"
        )

        body = {
            "contents": [
                {
                    "role": "user",
                    "parts": [
                        {"text": prompt_str},
                        {"inlineData": {"mimeType": "audio/wav", "data": audio_b64}},
                    ],
                }
            ],
            "generationConfig": {"temperature": 0.0},
        }

        client_kwargs: dict = {"timeout": 20.0}
        if self._transport is not None:
            client_kwargs["transport"] = self._transport

        resp: httpx.Response | None = None
        async with httpx.AsyncClient(**client_kwargs) as client:
            for model_id in self._candidate_models():
                url = (
                    f"https://generativelanguage.googleapis.com/v1beta/models/"
                    f"{model_id}:generateContent"
                )
                try:
                    resp = await client.post(url, headers={"x-goog-api-key": self.api_key}, json=body)
                except httpx.TimeoutException as exc:
                    raise TimeoutError("Gemini STT request timed out") from exc
                except httpx.RequestError as exc:
                    raise ConnectionError("Gemini STT network error") from exc

                if resp.status_code == 404:
                    logger.warning("Gemini STT model '%s' unavailable (404); trying fallback model.", model_id)
                    continue
                break

        if resp is None or resp.status_code == 404:
            raise LookupError("Gemini STT model unavailable (404)")
        if resp.status_code in (401, 403):
            raise PermissionError(f"Gemini STT auth error {resp.status_code}")
        if resp.status_code == 429:
            raise RuntimeError("Gemini STT rate limit 429")
        if resp.status_code != 200:
            raise RuntimeError(f"Gemini STT error {resp.status_code}")

        payload = resp.json()
        candidates = payload.get("candidates") or []
        if not candidates:
            return ""
        parts = (candidates[0].get("content") or {}).get("parts") or []
        joined = " ".join(str(p.get("text") or "").strip() for p in parts if p.get("text"))
        return joined.strip()
