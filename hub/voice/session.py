import logging
import re
import time
import uuid

from hub.config import settings
from hub.voice.stt.base import normalize_language_hint
from hub.voice.vad import VADDetector

logger = logging.getLogger(__name__)

def strip_wake_phrase(text: str, assistant_name: str = settings.ASSISTANT_NAME) -> str:
    cleaned = text.strip()
    names: list[str] = []
    for candidate in [assistant_name, *settings.ASSISTANT_ALIASES]:
        low = str(candidate).strip().lower()
        if low and low not in names:
            names.append(low)
    for name in names:
        esc = re.escape(name)
        for p in (rf"^(?:hey|ok|hi|hello)\s+{esc}[,\.\s!]*", rf"^{esc}[,\.\s!]*"):
            cleaned = re.sub(p, "", cleaned, flags=re.IGNORECASE).strip()
    return cleaned


_STT_HALLUCINATION_RE = re.compile(
    r"^(?:[\W_]+|thank\s+you(?:\s+for\s+watching)?|thanks(?:\s+for\s+watching)?|"
    r"you|bye|subtitles?\s+by.*|amara\.org)$",
    re.IGNORECASE,
)


def is_stt_hallucination(phrase: str) -> bool:
    """Return True for empty, punctuation-only, or known Whisper silence artifacts."""
    cleaned = re.sub(r"[\.\!\?,;:]+$", "", (phrase or "").strip()).strip()
    if not cleaned:
        return True
    return bool(_STT_HALLUCINATION_RE.match(cleaned))

def classify_spoken_confirmation(text: str) -> bool | None:
    lower = text.strip().lower()
    yes_phrases = ("go ahead", "do it", "theek hai", "thik hai", "kar do", "bhej do")
    no_phrases = ("never mind", "mat karo", "nahi chahiye", "cancel chey", "vaddu le")
    yes_terms = {
        "yes", "yeah", "yep", "confirm", "sure", "ok", "okay", "please",
        "haan", "ha", "han", "ji", "bilkul", "karo", "bhejo", "हाँ", "हां", "ठीक",
        "avunu", "avnu", "sare", "chey", "cheyyi", "pampu", "అవును", "సరే", "చెయ్",
    }
    no_terms = {
        "no", "nope", "cancel", "stop", "nevermind", "abort", "dont", "don't",
        "nahi", "na", "mat", "ruko", "नहीं", "रुको",
        "oddu", "vaddu", "aapu", "వద్దు", "ఆపు",
    }

    if any(p in lower for p in no_phrases):
        return False
    if any(p in lower for p in yes_phrases):
        return True

    words = re.findall(r"[^\s.,!?;:\"'()]+", lower)
    if any(w in no_terms for w in words):
        return False
    if any(w in yes_terms for w in words):
        return True
    return None

class VoiceSession:
    def __init__(self, user_id: str, device_id: str, mode: str = "push_to_talk", language: str | None = None):
        self.session_id: str = f"vses-{uuid.uuid4().hex[:8]}"
        self.user_id: str = user_id
        self.device_id: str = device_id
        self.mode: str = mode
        self.language: str = normalize_language_hint(language or settings.STT_LANGUAGE)
        self.state: str = "idle"  # "listening", "thinking", "speaking", "waiting_for_voice_answer"
        self.vad = VADDetector()
        self.pending_confirmation_id: str | None = None
        self.waiting_for_confirmation: bool = False
        self.waiting_for_clarification: bool = False
        self.reprompt_count: int = 0
        self.created_at: float = time.time()
        self.last_transcript: str = ""

    def start_listening(self):
        self.state = "listening"
        self.vad.reset()

    def add_audio_frame(self, pcm_frame: bytes) -> tuple[str, float]:
        return self.vad.process_frame(pcm_frame)

    def get_audio_bytes(self) -> bytes:
        return self.vad.get_audio_bytes()

    def set_pending_confirmation(self, confirmation_id: str):
        self.pending_confirmation_id = confirmation_id
        self.waiting_for_confirmation = True
        self.waiting_for_clarification = False
        self.reprompt_count = 0

    def set_pending_clarification(self):
        self.waiting_for_clarification = True
        self.waiting_for_confirmation = False
        self.pending_confirmation_id = None
        self.reprompt_count = 0

    def clear_pending(self):
        self.pending_confirmation_id = None
        self.waiting_for_confirmation = False
        self.waiting_for_clarification = False
        self.reprompt_count = 0

class VoiceSessionManager:
    def __init__(self):
        self._sessions: dict[str, VoiceSession] = {}

    def get_or_create(self, user_id: str, device_id: str, mode: str = "push_to_talk") -> VoiceSession:
        key = f"{user_id}:{device_id}"
        if key not in self._sessions:
            self._sessions[key] = VoiceSession(user_id, device_id, mode)
        return self._sessions[key]

    def remove(self, user_id: str, device_id: str):
        key = f"{user_id}:{device_id}"
        self._sessions.pop(key, None)

voice_session_manager = VoiceSessionManager()
