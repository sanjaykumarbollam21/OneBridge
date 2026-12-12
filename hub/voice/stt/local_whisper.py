import asyncio
import io
import logging

from hub.config import settings
from hub.voice.stt.base import (
    STTProvider,
    build_stt_prompt,
    normalize_language_hint,
    pcm_to_wav_bytes,
)

logger = logging.getLogger(__name__)

SUPPORTED_LOCAL_WHISPER_MODELS: tuple[str, ...] = ("large-v3-turbo", "large-v3", "medium")

_MODEL_PRESETS = {
    "turbo": "large-v3-turbo",
    "fast": "large-v3-turbo",
    "large-v3-turbo": "large-v3-turbo",
    "quality": "large-v3",
    "accurate": "large-v3",
    "large-v3": "large-v3",
    "medium": "medium",
    "balanced": "medium",
    "light": "medium",
}


def resolve_local_whisper_model(model_size: str | None) -> str:
    raw = (model_size or settings.LOCAL_WHISPER_MODEL or "large-v3-turbo").strip()
    mapped = _MODEL_PRESETS.get(raw.lower())
    if mapped in SUPPORTED_LOCAL_WHISPER_MODELS:
        return mapped
    logger.warning(
        "Unsupported local Whisper model '%s'; defaulting to large-v3-turbo.",
        raw,
    )
    return "large-v3-turbo"


class LocalWhisperSTTProvider(STTProvider):
    name = "local_whisper"

    def __init__(
        self,
        model_size: str | None = None,
        device: str | None = None,
        compute_type: str | None = None,
    ):
        self.model_size = resolve_local_whisper_model(model_size)
        self.device = device or settings.LOCAL_WHISPER_DEVICE or "cpu"
        self.compute_type = compute_type or settings.LOCAL_WHISPER_COMPUTE_TYPE or "int8"
        self._model = None

    def _load_model(self):
        if self._model is None:
            try:
                from faster_whisper import WhisperModel

                self._model = WhisperModel(
                    self.model_size,
                    device=self.device,
                    compute_type=self.compute_type,
                )
                logger.info(
                    "faster-whisper model loaded (model=%s, device=%s, compute_type=%s).",
                    self.model_size,
                    self.device,
                    self.compute_type,
                )
            except ImportError as exc:
                raise RuntimeError("faster-whisper is not installed for local STT") from exc

    def _run_transcribe(self, wav_bytes: bytes, language: str) -> str:
        norm_lang = normalize_language_hint(language)
        wav_io = io.BytesIO(wav_bytes)
        segments, _ = self._model.transcribe(
            wav_io,
            beam_size=2,
            language=None if norm_lang == "auto" else norm_lang,
            initial_prompt=build_stt_prompt(norm_lang),
            vad_filter=True,
        )
        return " ".join(seg.text.strip() for seg in segments if getattr(seg, "text", "").strip()).strip()

    async def transcribe(
        self,
        pcm_bytes: bytes,
        sample_rate: int = 16000,
        language: str = "auto",
    ) -> str:
        self._load_model()
        wav_bytes = pcm_to_wav_bytes(pcm_bytes, sample_rate=sample_rate)
        return await asyncio.to_thread(self._run_transcribe, wav_bytes, language)
