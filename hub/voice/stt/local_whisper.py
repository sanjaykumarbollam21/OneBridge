import asyncio
import importlib.util
import logging
import threading

import numpy as np

from hub.config import settings
from hub.voice.stt.base import (
    STTProvider,
    build_stt_prompt,
    normalize_language_hint,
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


def resolve_compute_type(device: str, requested: str | None, ctranslate2_module=None) -> str:
    """Resolve a CTranslate2 compute type supported by the active device."""
    req = (requested or "int8").strip() or "int8"
    ct2 = ctranslate2_module
    if ct2 is None:
        try:
            import ctranslate2 as ct2  # type: ignore[no-redef]
        except ImportError:
            return req

    try:
        supported = set(ct2.get_supported_compute_types(device))
    except Exception:
        return req

    if req in supported:
        return req

    preferences = (
        ("int8", "float32", "int8_float32", "int16")
        if req == "float16"
        else ("float32", "int8", "int8_float32", "int16")
    )
    fallback = next((cand for cand in preferences if cand in supported), None)
    if fallback is None:
        return req

    logger.warning(
        "CTranslate2 compute_type '%s' unsupported on device '%s'; using '%s'.",
        req,
        device,
        fallback,
    )
    return fallback


def pcm16_to_float32_16k(pcm_bytes: bytes, sample_rate: int = 16000) -> np.ndarray:
    """Convert raw 16-bit mono PCM bytes to normalized 16 kHz float32 ndarray (bypassing PyAV)."""
    trimmed_len = len(pcm_bytes) - (len(pcm_bytes) % 2)
    if trimmed_len <= 0:
        return np.empty(0, dtype=np.float32)
    samples = np.frombuffer(pcm_bytes[:trimmed_len], dtype=np.int16).astype(np.float32) / 32768.0
    if sample_rate > 0 and sample_rate != 16000 and samples.size > 1:
        new_len = max(1, round(samples.size * 16000.0 / float(sample_rate)))
        xp = np.linspace(0.0, 1.0, num=samples.size, endpoint=False)
        x_new = np.linspace(0.0, 1.0, num=new_len, endpoint=False)
        samples = np.interp(x_new, xp, samples).astype(np.float32)
    return samples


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
        requested_compute = compute_type or settings.LOCAL_WHISPER_COMPUTE_TYPE or "int8"
        self._requested_compute_type = requested_compute
        self.compute_type = requested_compute
        self._model = None
        self._model_lock = threading.Lock()

    def is_available(self) -> bool:
        """Return True if a model is loaded or faster_whisper is installed."""
        if self._model is not None:
            return True
        return importlib.util.find_spec("faster_whisper") is not None

    def _load_model(self):
        if self._model is not None:
            return
        with self._model_lock:
            if self._model is None:
                try:
                    from faster_whisper import WhisperModel

                    resolved_compute = resolve_compute_type(self.device, self._requested_compute_type)
                    self.compute_type = resolved_compute
                    self._model = WhisperModel(
                        self.model_size,
                        device=self.device,
                        compute_type=resolved_compute,
                    )
                    logger.info(
                        "faster-whisper model loaded (model=%s, device=%s, compute_type=%s).",
                        self.model_size,
                        self.device,
                        resolved_compute,
                    )
                except ImportError as exc:
                    raise RuntimeError("faster-whisper is not installed for local STT") from exc

    def _run_transcribe(self, audio_f32: np.ndarray, language: str) -> str:
        if audio_f32.size == 0:
            return ""
        norm_lang = normalize_language_hint(language)
        segments, _ = self._model.transcribe(
            audio_f32,
            beam_size=2,
            language=None if norm_lang == "auto" else norm_lang,
            initial_prompt=build_stt_prompt(norm_lang),
            vad_filter=True,
            condition_on_previous_text=False,
        )
        return " ".join(seg.text.strip() for seg in segments if getattr(seg, "text", "").strip()).strip()

    async def transcribe(
        self,
        pcm_bytes: bytes,
        sample_rate: int = 16000,
        language: str = "auto",
    ) -> str:
        if not pcm_bytes:
            return ""
        self._load_model()
        audio_f32 = pcm16_to_float32_16k(pcm_bytes, sample_rate=sample_rate)
        return await asyncio.to_thread(self._run_transcribe, audio_f32, language)
