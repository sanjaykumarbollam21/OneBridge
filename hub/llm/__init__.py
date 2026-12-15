import logging
from typing import Any

from pydantic import BaseModel

from hub.llm.gemini import GeminiProvider
from hub.llm.groq import GroqProvider
from hub.llm.ollama import OllamaProvider
from hub.llm.provider import LLMProvider, MockLLMProvider
from hub.security.redaction import is_cloud_provider, redact_messages

logger = logging.getLogger(__name__)

class LLMOrchestrator:
    def __init__(self):
        self.mock_provider: MockLLMProvider | None = None

    def get_providers_for_task(self, task_type: str = "intent") -> list[LLMProvider]:
        if self.mock_provider is not None:
            return [self.mock_provider]

        if task_type == "planning":
            # Gemini -> Groq -> Ollama
            return [GeminiProvider(), GroqProvider(), OllamaProvider()]
        else:
            # Intent parsing / quick dialog: Groq -> Gemini -> Ollama
            return [GroqProvider(), GeminiProvider(), OllamaProvider()]

    async def complete_with_fallback(
        self,
        messages: list[dict[str, str]],
        schema: type[BaseModel] | dict[str, Any] | None = None,
        task_type: str = "intent",
        custom_providers: list[LLMProvider] | None = None
    ) -> str | dict[str, Any] | list[dict[str, Any]]:
        providers = custom_providers or self.get_providers_for_task(task_type)
        last_error = None

        import time

        from hub.reliability.breaker import circuit_registry
        from hub.reliability.health import metrics_collector

        for provider in providers:
            breaker = circuit_registry.get_breaker(provider.name)
            if not breaker.can_execute():
                logger.info(f"Skipping {provider.name}: circuit breaker is OPEN")
                continue

            start_t = time.time()
            try:
                logger.info(f"Attempting LLM completion with provider: {provider.name}")
                outbound_messages = redact_messages(messages) if is_cloud_provider(provider) else messages
                result = await provider.complete(outbound_messages, schema=schema)
                breaker.record_success()
                metrics_collector.record_llm_latency(time.time() - start_t)
                return result
            except Exception as e:
                breaker.record_failure()
                metrics_collector.record_provider_failure(provider.name)
                logger.warning("Provider %s failed (%s). Falling back to next...", provider.name, type(e).__name__)
                last_error = e

        raise RuntimeError(f"All LLM providers failed. Last error: {last_error}")

llm_orchestrator = LLMOrchestrator()

__all__ = [
    "GeminiProvider",
    "GroqProvider",
    "LLMOrchestrator",
    "LLMProvider",
    "MockLLMProvider",
    "OllamaProvider",
    "llm_orchestrator"
]
