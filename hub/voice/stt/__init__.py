import logging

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
)

logger = logging.getLogger(__name__)


class STTOrchestrator:
    def __init__(self):
        self.mock_provider: MockSTTProvider | None = None

    def get_providers(self) -> list[STTProvider]:
        if self.mock_provider is not None:
            return [self.mock_provider]

        preferred = (settings.DEFAULT_STT_PROVIDER or "local_whisper").strip().lower()
        has_gemini = bool(settings.GEMINI_API_KEY)

        if preferred == "gemini" and has_gemini:
            return [GeminiSTTProvider(), LocalWhisperSTTProvider()]

        providers: list[STTProvider] = [LocalWhisperSTTProvider()]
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
        last_error = None

        import time

        from hub.reliability.breaker import circuit_registry
        from hub.reliability.health import metrics_collector

        for p in providers:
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
                logger.warning(f"STT provider {p.name} failed: {e}. Trying fallback...")
                last_error = e

        raise RuntimeError(f"All STT providers failed. Last error: {last_error}")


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
