import logging

from hub.config import settings
from hub.voice.stt.assemblyai_stt import AssemblyAISTTProvider
from hub.voice.stt.base import MockSTTProvider, STTProvider
from hub.voice.stt.groq_stt import GroqSTTProvider
from hub.voice.stt.local_whisper import LocalWhisperSTTProvider

logger = logging.getLogger(__name__)

class STTOrchestrator:
    def __init__(self):
        self.mock_provider: MockSTTProvider | None = None

    def get_providers(self) -> list[STTProvider]:
        if self.mock_provider is not None:
            return [self.mock_provider]

        preferred = (settings.DEFAULT_STT_PROVIDER or "groq").strip().lower()
        has_assemblyai = bool(settings.ASSEMBLYAI_API_KEY)

        if preferred == "assemblyai":
            return [AssemblyAISTTProvider(), GroqSTTProvider(), LocalWhisperSTTProvider()]
        if preferred in ("local", "local_whisper", "whisper"):
            providers: list[STTProvider] = [LocalWhisperSTTProvider(), GroqSTTProvider()]
            if has_assemblyai:
                providers.append(AssemblyAISTTProvider())
            return providers

        providers = [GroqSTTProvider()]
        if has_assemblyai:
            providers.append(AssemblyAISTTProvider())
        providers.append(LocalWhisperSTTProvider())
        return providers

    async def transcribe_with_fallback(
        self,
        pcm_bytes: bytes,
        sample_rate: int = 16000,
        custom_providers: list[STTProvider] | None = None
    ) -> str:
        providers = custom_providers or self.get_providers()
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
                logger.info(f"Attempting STT transcription with provider: {p.name}")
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
    "AssemblyAISTTProvider",
    "GroqSTTProvider",
    "LocalWhisperSTTProvider",
    "MockSTTProvider",
    "STTOrchestrator",
    "STTProvider",
    "stt_orchestrator"
]
