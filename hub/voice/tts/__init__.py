from hub.voice.tts.base import MockTTSProvider, TTSProvider
from hub.voice.tts.piper_tts import PiperTTSProvider


class TTSOrchestrator:
    def __init__(self):
        self.mock_provider: MockTTSProvider | None = None

    def get_provider(self) -> TTSProvider:
        if self.mock_provider is not None:
            return self.mock_provider
        return PiperTTSProvider()

    async def synthesize(self, text: str) -> bytes:
        provider = self.get_provider()
        return await provider.synthesize(text)

tts_orchestrator = TTSOrchestrator()

__all__ = [
    "MockTTSProvider",
    "PiperTTSProvider",
    "TTSOrchestrator",
    "TTSProvider",
    "tts_orchestrator"
]
