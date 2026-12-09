import hashlib
import hmac
import re
import secrets
import time
from collections import deque

from fastapi import APIRouter, Depends
from pydantic import BaseModel, Field

from hub.auth import get_current_device
from hub.config import settings
from hub.db import Device
from hub.reliability.health import metrics_collector
from hub.skills.base import Skill, skill_registry

router = APIRouter(prefix="/sms", tags=["sms"])

# Ephemeral per-process salt so repeat-recipient soft confirmation resets on Hub restart.
_EPHEMERAL_HMAC_KEY: bytes = secrets.token_bytes(32)


def extract_digits(number: str) -> str:
    return re.sub(r"\D", "", number or "")


def format_last4(number: str) -> str:
    digits = extract_digits(number)
    if len(digits) >= 4:
        return digits[-4:]
    return digits or "unknown"


def normalize_e164(number: str, default_country_code: str = settings.SMS_DEFAULT_COUNTRY_CODE) -> str:
    raw = (number or "").strip()
    if not raw:
        return ""
    if raw.startswith("+"):
        digits = extract_digits(raw)
        return f"+{digits}" if digits else ""
    digits = extract_digits(raw)
    if not digits:
        return ""
    # Strip leading national trunk zero (e.g., 09876543210 -> 9876543210)
    if len(digits) == 11 and digits.startswith("0"):
        digits = digits[1:]
    cc = default_country_code if default_country_code.startswith("+") else f"+{default_country_code}"
    if len(digits) == 10:
        return f"{cc}{digits}"
    if len(digits) > 10 and digits.startswith(extract_digits(cc)):
        return f"+{digits}"
    return f"+{digits}"


def is_blocked_short_code(number: str) -> bool:
    raw = (number or "").strip()
    if not raw:
        return True
    if any(ch in raw for ch in ("*", "#")):
        return True
    digits = extract_digits(raw)
    if len(digits) < 7:
        return True
    for prefix in settings.SMS_BLOCKED_PREFIXES:
        if digits.startswith(prefix):
            return True
    return False


class SMSRateLimiter:
    """
    Enforces per-user SMS rate limits (5/hr and 20/day) and tracks repeat recipients
    within the current Hub process lifecycle using a salted HMAC hash set.
    """

    def __init__(
        self,
        max_per_hour: int = settings.SMS_MAX_PER_HOUR,
        max_per_day: int = settings.SMS_MAX_PER_DAY,
    ):
        self.max_per_hour = max_per_hour
        self.max_per_day = max_per_day
        # user_id -> deque[float] of send timestamps
        self._history: dict[str, deque[float]] = {}
        # user_id -> set[str] of HMAC digests
        self._repeat_recipients: dict[str, set[str]] = {}

    def _prune(self, user_id: str, now: float) -> deque[float]:
        q = self._history.setdefault(user_id, deque())
        day_cutoff = now - 86400.0
        while q and q[0] < day_cutoff:
            q.popleft()
        return q

    def _hash_recipient(self, user_id: str, target_identifier: str) -> str:
        norm = normalize_e164(target_identifier) or (target_identifier or "").strip().lower()
        msg = f"{user_id}:{norm}".encode()
        return hmac.new(_EPHEMERAL_HMAC_KEY, msg, hashlib.sha256).hexdigest()

    def check_allowed(self, user_id: str, number: str) -> tuple[bool, str | None]:
        if number and is_blocked_short_code(number):
            metrics_collector.record_sms_blocked("blocked_prefix")
            return False, "Recipient number is a blocked short code or premium prefix."

        now = time.time()
        q = self._prune(user_id, now)
        hour_cutoff = now - 3600.0
        hour_count = sum(1 for ts in q if ts >= hour_cutoff)
        day_count = len(q)

        if hour_count >= self.max_per_hour:
            metrics_collector.record_sms_blocked("rate_limit_hour")
            return False, f"Hourly SMS limit reached ({self.max_per_hour}/hour)."
        if day_count >= self.max_per_day:
            metrics_collector.record_sms_blocked("rate_limit_day")
            return False, f"Daily SMS limit reached ({self.max_per_day}/day)."
        return True, None

    def record_sent(self, user_id: str, recipient_identifier: str) -> None:
        now = time.time()
        q = self._prune(user_id, now)
        q.append(now)
        digest = self._hash_recipient(user_id, recipient_identifier)
        self._repeat_recipients.setdefault(user_id, set()).add(digest)
        metrics_collector.record_sms_sent("ok")

    def is_repeat_recipient(self, user_id: str, recipient_identifier: str) -> bool:
        if not recipient_identifier:
            return False
        digest = self._hash_recipient(user_id, recipient_identifier)
        return digest in self._repeat_recipients.get(user_id, set())

    def get_quota(self, user_id: str) -> dict[str, int]:
        now = time.time()
        q = self._prune(user_id, now)
        hour_cutoff = now - 3600.0
        hour_used = sum(1 for ts in q if ts >= hour_cutoff)
        day_used = len(q)
        return {
            "hour_used": hour_used,
            "hour_limit": self.max_per_hour,
            "hour_remaining": max(0, self.max_per_hour - hour_used),
            "day_used": day_used,
            "day_limit": self.max_per_day,
            "day_remaining": max(0, self.max_per_day - day_used),
        }

    def reset(self) -> None:
        self._history.clear()
        self._repeat_recipients.clear()


sms_rate_limiter = SMSRateLimiter()


class SendSMSParams(BaseModel):
    recipient: str = Field(..., min_length=1, description="Recipient contact name or phone number")
    text: str = Field(..., min_length=1, max_length=1600, description="SMS message body")
    number: str | None = Field(None, description="Explicit E.164 or local phone number")
    recipient_label: str | None = Field(None, description="Resolved contact display label")


class SendSMSSkill(Skill):
    name = "send_sms"
    description = "Send an SMS text message from the user's Android phone to a saved contact or phone number."
    parameters = SendSMSParams
    supported_platforms = ["android"]
    default_target = "phone"
    confirmation = "hard"
    action = "send_sms"

    def get_confirmation_level(self, params: dict) -> str:
        user_id = params.get("_user_id")
        target_id = params.get("number") or params.get("recipient") or ""
        if user_id and sms_rate_limiter.is_repeat_recipient(user_id, target_id):
            return "soft"
        return "hard"


def register_sms_skills() -> None:
    skill_registry.register(SendSMSSkill())


@router.get("/quota")
async def get_sms_quota(current_device: Device = Depends(get_current_device)) -> dict:
    return {
        "quota": sms_rate_limiter.get_quota(current_device.user_id),
        "blocked_prefixes": settings.SMS_BLOCKED_PREFIXES,
        "default_country_code": settings.SMS_DEFAULT_COUNTRY_CODE,
    }
