import io
import wave
from abc import ABC, abstractmethod
from typing import Literal

LanguageHint = Literal["auto", "en", "hi", "te"]
SUPPORTED_STT_LANGUAGES: tuple[str, ...] = ("auto", "en", "hi", "te")

_LANGUAGE_ALIASES: dict[str, LanguageHint] = {
    "auto": "auto",
    "hinglish": "auto",
    "tenglish": "auto",
    "en": "en",
    "en-in": "en",
    "en-us": "en",
    "english": "en",
    "hi": "hi",
    "hi-in": "hi",
    "hindi": "hi",
    "te": "te",
    "te-in": "te",
    "telugu": "te",
}

_LANGUAGE_PROMPTS: dict[LanguageHint, str] = {
    "auto": (
        "Hey OneBridge, OneBridge, open WhatsApp, WhatsApp open chey, YouTube open chey, "
        "Settings open chey, call Mom, Wi-Fi on chey, timer pettu, DND band karo, "
        "alarm lagao, screenshot teeyi, battery entha, Bluetooth on karo, mobile data off chey."
    ),
    "en": (
        "Hey OneBridge, open WhatsApp, open YouTube, call Mom, set a timer for 5 minutes, "
        "turn on Wi-Fi, turn off mobile data, take a screenshot, lock my PC."
    ),
    "hi": (
        "Hey OneBridge, WhatsApp kholo, Mom ko call karo, WhatsApp bhejo, 10 minutes ka timer lagao, "
        "DND band karo, Wi-Fi on karo, torch jalao, screenshot lo, PC lock karo."
    ),
    "te": (
        "Hey OneBridge, WhatsApp open chey, YouTube open chey, Amma ki call chey, "
        "WhatsApp pampu, timer pettu, Wi-Fi on chey, mobile data off chey, DND pettu, "
        "screenshot teeyi, PC lock chey."
    ),
}


def normalize_language_hint(language: str | None) -> LanguageHint:
    """Canonicalize client/config language hints to 'auto' | 'en' | 'hi' | 'te'."""
    if not language:
        return "auto"
    low = str(language).strip().lower()
    return _LANGUAGE_ALIASES.get(low, "auto")


def build_stt_prompt(language: str | None = "auto") -> str:
    """Return a compact assistant vocabulary prompt to stabilize mixed-language STT."""
    return _LANGUAGE_PROMPTS[normalize_language_hint(language)]


def pcm_to_wav_bytes(pcm_bytes: bytes, sample_rate: int = 16000, num_channels: int = 1, sampwidth: int = 2) -> bytes:
    """Convert raw PCM audio bytes to a complete WAV file in memory."""
    buf = io.BytesIO()
    with wave.open(buf, "wb") as wf:
        wf.setnchannels(num_channels)
        wf.setsampwidth(sampwidth)
        wf.setframerate(sample_rate)
        wf.writeframes(pcm_bytes)
    return buf.getvalue()


class STTProvider(ABC):
    name: str
    is_cloud: bool = False

    @abstractmethod
    async def transcribe(
        self,
        pcm_bytes: bytes,
        sample_rate: int = 16000,
        language: str = "auto",
    ) -> str:
        """Transcribe raw PCM audio to text."""


class MockSTTProvider(STTProvider):
    name = "mock_stt"

    def __init__(self, default_transcript: str = "lock my pc"):
        self.transcripts: list[str] = [default_transcript]
        self.call_count: int = 0
        self.last_language: str = "auto"

    def set_transcript(self, transcript: str):
        self.transcripts = [transcript]

    async def transcribe(
        self,
        pcm_bytes: bytes,
        sample_rate: int = 16000,
        language: str = "auto",
    ) -> str:
        self.call_count += 1
        self.last_language = normalize_language_hint(language)
        if self.transcripts:
            return self.transcripts.pop(0)
        return "Hey OneBridge, lock my pc"
