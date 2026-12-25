import logging
import threading

from hub.config import settings
from hub.security.redaction import is_cloud_provider, redact_outbound_text
from hub.voice.stt.base import (
    SUPPORTED_STT_LANGUAGES,
    LanguageHint,
    MockSTTProvider,
    STTProvider,
    build_stt_prompt,
    normalize_language_hint,
)
from hub.voice.stt.gemini_stt import GeminiSTTProvider
from hub.voice.stt.local_whisper import (
    SUPPORTED_LOCAL_WHISPER_MODELS,
    LocalWhisperSTTProvider,
    resolve_local_whisper_model,
)

logger = logging.getLogger(__name__)


class STTOrchestrator:
    def __init__(self):
        self.mock_provider: MockSTTProvider | None = None
        self._local_whisper_cache: LocalWhisperSTTProvider | None = None
        self._local_whisper_lock = threading.Lock()

    def _get_local_whisper(self) -> LocalWhisperSTTProvider:
        target_model = resolve_local_whisper_model(settings.LOCAL_WHISPER_MODEL)
        target_device = settings.LOCAL_WHISPER_DEVICE or "cpu"
        target_compute = settings.LOCAL_WHISPER_COMPUTE_TYPE or "int8"
        with self._local_whisper_lock:
            cached = self._local_whisper_cache
            if (
                cached is None
                or cached.device != target_device
                or cached.model_size != target_model
                or getattr(cached, "_requested_compute_type", cached.compute_type) != target_compute
            ):
                cached = LocalWhisperSTTProvider(
                    model_size=target_model,
                    device=target_device,
                    compute_type=target_compute,
                )
                self._local_whisper_cache = cached
            return cached

    def get_providers(self) -> list[STTProvider]:
        if self.mock_provider is not None:
            return [self.mock_provider]

        preferred = (settings.DEFAULT_STT_PROVIDER or "local_whisper").strip().lower()
        has_gemini = bool(settings.GEMINI_API_KEY)
        local_prov = self._get_local_whisper()

        if preferred == "gemini" and has_gemini:
            return [GeminiSTTProvider(), local_prov]

        providers: list[STTProvider] = [local_prov]
        if has_gemini:
            providers.append(GeminiSTTProvider())
        return providers

    async def transcribe_with_fallback(
        self,
        pcm_bytes: bytes,
        sample_rate: int = 16000,
        custom_providers: list[STTProvider] | None = None,
        language: str | None = None,
        prompt: str | None = None,
    ) -> str:
        providers = custom_providers or self.get_providers()
        norm_lang = normalize_language_hint(language or settings.STT_LANGUAGE)
        last_error: Exception | None = None
        missing_local_error: Exception | None = None

        import time

        from hub.reliability.breaker import circuit_registry
        from hub.reliability.health import metrics_collector

        for p in providers:
            if isinstance(p, LocalWhisperSTTProvider) and not p.is_available():
                missing_local_error = RuntimeError("faster-whisper is not installed for local STT")
                logger.info("Local Whisper STT skipped: faster-whisper not installed; trying configured fallback.")
                continue

            breaker = circuit_registry.get_breaker(p.name)
            if not breaker.can_execute():
                logger.info(f"Skipping STT provider {p.name}: circuit breaker is OPEN")
                continue

            start_t = time.time()
            try:
                logger.info(
                    "Attempting STT transcription with provider: %s (language=%s)",
                    p.name,
                    norm_lang,
                )
                outbound_prompt = (
                    redact_outbound_text(prompt)
                    if (prompt is not None and is_cloud_provider(p))
                    else prompt
                )
                try:
                    if outbound_prompt is not None:
                        transcript = await p.transcribe(
                            pcm_bytes,
                            sample_rate=sample_rate,
                            language=norm_lang,
                            prompt=outbound_prompt,
                        )
                    else:
                        transcript = await p.transcribe(
                            pcm_bytes,
                            sample_rate=sample_rate,
                            language=norm_lang,
                        )
                except TypeError:
                    try:
                        transcript = await p.transcribe(
                            pcm_bytes,
                            sample_rate=sample_rate,
                            language=norm_lang,
                        )
                    except TypeError:
                        transcript = await p.transcribe(pcm_bytes, sample_rate=sample_rate)
                if transcript is not None:
                    breaker.record_success()
                    metrics_collector.record_stt_latency(time.time() - start_t)
                    return transcript
            except Exception as e:
                breaker.record_failure()
                metrics_collector.record_provider_failure(p.name)
                logger.warning("STT provider %s failed (%s). Trying fallback...", p.name, type(e).__name__)
                last_error = e

        if last_error is not None:
            raise last_error
        if missing_local_error is not None:
            raise missing_local_error
        raise ConnectionError("STT circuit breaker open; service temporarily unavailable")


stt_orchestrator = STTOrchestrator()

__all__ = [
    "SUPPORTED_LOCAL_WHISPER_MODELS",
    "SUPPORTED_STT_LANGUAGES",
    "GeminiSTTProvider",
    "LanguageHint",
    "LocalWhisperSTTProvider",
    "MockSTTProvider",
    "STTOrchestrator",
    "STTProvider",
    "build_stt_prompt",
    "normalize_language_hint",
    "stt_orchestrator",
]
