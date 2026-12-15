import copy
import re
from typing import Any

REDACTED_OTP = "[REDACTED_OTP]"
REDACTED_CARD = "[REDACTED_CARD]"
REDACTED_PHONE = "[REDACTED_PHONE]"
REDACTED_SECRET = "[REDACTED_SECRET]"

_BENIGN_STATUS_WORDS: frozenset[str] = frozenset({
    "changed",
    "correct",
    "disabled",
    "empty",
    "enabled",
    "expired",
    "forgotten",
    "incorrect",
    "invalid",
    "locked",
    "missing",
    "ok",
    "required",
    "reset",
    "safe",
    "set",
    "unknown",
    "unlocked",
    "unset",
    "updated",
    "valid",
    "wrong",
})

# PEM private keys
_PEM_PRIVATE_KEY_RE = re.compile(
    r"-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----[\s\S]*?-----END [A-Z0-9 ]*PRIVATE KEY-----"
)

# JWTs (three base64url segments starting with eyJ)
_JWT_RE = re.compile(
    r"\beyJ[A-Za-z0-9_-]{8,}\.eyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\b"
)

# Known API key / token formats
_KNOWN_TOKEN_RE = re.compile(
    r"\b(?:"
    r"AIza[0-9A-Za-z_-]{20,}"
    r"|sk-(?:proj-|live-|test-)?[A-Za-z0-9_-]{16,}"
    r"|(?:pk|rk)_(?:live|test)_[0-9A-Za-z]{16,}"
    r"|gsk_[A-Za-z0-9]{16,}"
    r"|github_pat_[A-Za-z0-9_]{20,}"
    r"|gh[pousr]_[A-Za-z0-9]{20,}"
    r"|xox[baprs]-[A-Za-z0-9-]{10,}"
    r"|AKIA[0-9A-Z]{16}"
    r"|hf_[A-Za-z0-9]{20,}"
    r")\b"
)

# Bearer authorization headers
_BEARER_RE = re.compile(
    r"(?i)\b(Bearer\s+)(?!\[REDACTED_)[A-Za-z0-9._~+/=-]{12,}"
)

# Query-string credentials (?key=..., &token=..., etc.)
_URL_QUERY_SECRET_RE = re.compile(
    r"(?i)([?&](?:api_?key|key|token|access_token|secret|password|passwd|auth)=)"
    r"(?!\[REDACTED_)([^&\s]+)"
)

# Uppercase env-style secret assignments (e.g. ONEBRIDGE_GEMINI_API_KEY=...)
_ENV_SECRET_RE = re.compile(
    r"\b([A-Z][A-Z0-9_]*(?:API_KEY|SECRET|TOKEN|PASSWORD|PASSWD|PRIVATE_KEY))"
    r"(\s*[:=]\s*)(?!\[REDACTED_)(\"[^\"\n]{2,}\"|'[^'\n]{2,}'|[^\s,;]+)"
)

# Natural-language / config secret assignments
_KEYVAL_SECRET_RE = re.compile(
    r"(?i)\b(password|passwd|pwd|passphrase|secret(?:[\s_-]?key)?|"
    r"api[\s_-]?key|access[\s_-]?token|auth[\s_-]?token|refresh[\s_-]?token|"
    r"private[\s_-]?key|client[\s_-]?secret|bearer[\s_-]?token|cvv|cvc)\b"
    r"(\s*(?:is|are|:|=)\s*)"
    r"(?!\[REDACTED_)(\"[^\"\n]{2,}\"|'[^'\n]{2,}'|[^\s,;\"'`\])]{3,})"
)

# Card numbers: 4-4-4-4 grouped, Amex 4-6-5, or contiguous 13-19 digits
_GROUPED_CARD_RE = re.compile(
    r"(?<!\+)\b(?:\d{4}[-\s]\d{4}[-\s]\d{4}[-\s]\d{1,4}(?:[-\s]\d{1,3})?|3\d{3}[-\s]\d{6}[-\s]\d{5})\b"
)
_CONTIGUOUS_CARD_RE = re.compile(r"(?<![+\d])\d{13,19}(?!\d)")

# OTPs (labeled prefix, labeled suffix, or verification-code context)
_OTP_PREFIX_RE = re.compile(
    r"(?i)(\b(?:otp|one[- ]?time\s*(?:password|passcode|pin|code)|"
    r"verification\s*code|auth(?:entication)?\s*code|security\s*code|"
    r"2fa\s*code|passcode|mpin|tpin|pin)\b"
    r"(?:\s*(?:is|hai|code|pin|:|=|-))?\s+)"
    r"(\d{4,8}|\d{3}[-\s]\d{3})\b"
)
_OTP_GENERIC_CODE_PREFIX_RE = re.compile(
    r"(?i)(\b(?:the\s+|my\s+|your\s+|this\s+|use\s+|enter\s+)?code\b\s*(?:is|:|=|-)\s*|"
    r"\b(?:use|enter)\s+(?:code\s+)?)"
    r"(\d{4,8})\b"
)
_OTP_SUFFIX_RE = re.compile(
    r"(?i)\b(\d{4,8}|\d{3}[-\s]\d{3})"
    r"(?=\s+(?:is\s+(?:my|your|the)\s+(?:otp|code|pin|passcode)|"
    r"to\s+verify\b|for\s+verification\b|otp\b|passcode\b|verification\s*code\b))"
)

# Phone numbers (international +E.164, grouped/parenthesized, Indian 5-5/10-digit, standalone 10-digit)
_INTL_PHONE_RE = re.compile(
    r"(?<!\w)\+\d{1,3}(?:[-.\s]?\(?\d{2,5}\)?){1,4}(?!\w)"
)
_GROUPED_PHONE_RE = re.compile(
    r"(?<!\d)(?:\(\d{3}\)\s*\d{3}[-.\s]?\d{4}|\d{3}[-.\s]\d{3}[-.\s]\d{4})\b"
)
_INDIAN_SPLIT_PHONE_RE = re.compile(r"\b0?[6-9]\d{4}[-\s]\d{5}\b")
_PLAIN_10_DIGIT_PHONE_RE = re.compile(r"(?<![+\d])0?\d{10}(?!\d)")
_LABELED_PHONE_RE = re.compile(
    r"(?i)(\b(?:phone|mobile|cell|tel|telephone|contact\s*number|whatsapp\s*number)\b"
    r"\s*(?:is|:|=)?\s*)(?!\[REDACTED_)(\+?\d[\d\s.-]{5,14}\d)\b"
)


def _digit_count(text: str) -> int:
    return sum(1 for ch in text if ch.isdigit())


def _replace_secret_keyval(match: re.Match[str]) -> str:
    label = match.group(1)
    sep = match.group(2)
    val = match.group(3)
    if "is" in sep.lower() or "are" in sep.lower():
        stripped = val.strip("\"'").lower()
        if stripped in _BENIGN_STATUS_WORDS:
            return match.group(0)
    return f"{label}{sep}{REDACTED_SECRET}"


def _replace_intl_phone(match: re.Match[str]) -> str:
    candidate = match.group(0)
    digits = _digit_count(candidate)
    if 7 <= digits <= 15:
        return REDACTED_PHONE
    return candidate


def _replace_labeled_phone(match: re.Match[str]) -> str:
    prefix = match.group(1)
    candidate = match.group(2)
    digits = _digit_count(candidate)
    if 7 <= digits <= 15:
        return f"{prefix}{REDACTED_PHONE}"
    return match.group(0)


def redact_outbound_text(text: str) -> str:
    """
    Redact OTPs, card numbers, phone numbers, and obvious secrets from text
    before sending it to any outbound cloud LLM or cloud STT endpoint.
    """
    if not text or not isinstance(text, str):
        return text

    out = _PEM_PRIVATE_KEY_RE.sub(REDACTED_SECRET, text)
    out = _JWT_RE.sub(REDACTED_SECRET, out)
    out = _KNOWN_TOKEN_RE.sub(REDACTED_SECRET, out)
    out = _BEARER_RE.sub(rf"\1{REDACTED_SECRET}", out)
    out = _URL_QUERY_SECRET_RE.sub(rf"\1{REDACTED_SECRET}", out)
    out = _ENV_SECRET_RE.sub(rf"\1\2{REDACTED_SECRET}", out)
    out = _KEYVAL_SECRET_RE.sub(_replace_secret_keyval, out)

    # Redact cards before OTPs and phones so 13-19 digit numbers are never misclassified
    out = _GROUPED_CARD_RE.sub(REDACTED_CARD, out)
    out = _CONTIGUOUS_CARD_RE.sub(REDACTED_CARD, out)

    # Redact OTPs before phones so short/spaced verification codes aren't merged
    out = _OTP_PREFIX_RE.sub(rf"\1{REDACTED_OTP}", out)
    out = _OTP_GENERIC_CODE_PREFIX_RE.sub(rf"\1{REDACTED_OTP}", out)
    out = _OTP_SUFFIX_RE.sub(REDACTED_OTP, out)

    # Redact phone numbers
    out = _INTL_PHONE_RE.sub(_replace_intl_phone, out)
    out = _GROUPED_PHONE_RE.sub(REDACTED_PHONE, out)
    out = _INDIAN_SPLIT_PHONE_RE.sub(REDACTED_PHONE, out)
    out = _PLAIN_10_DIGIT_PHONE_RE.sub(REDACTED_PHONE, out)
    out = _LABELED_PHONE_RE.sub(_replace_labeled_phone, out)

    return out


def redact_messages(messages: list[dict[str, Any]]) -> list[dict[str, Any]]:
    """Return a deep-copied message list with outbound text content redacted."""
    redacted: list[dict[str, Any]] = []
    for msg in messages:
        if not isinstance(msg, dict):
            redacted.append(msg)
            continue
        copied = copy.deepcopy(msg)
        content = copied.get("content")
        if isinstance(content, str):
            copied["content"] = redact_outbound_text(content)
        parts = copied.get("parts")
        if isinstance(parts, list):
            for part in parts:
                if isinstance(part, dict) and isinstance(part.get("text"), str):
                    part["text"] = redact_outbound_text(part["text"])
        redacted.append(copied)
    return redacted


def is_cloud_provider(provider: Any) -> bool:
    """Determine whether an LLM or STT provider sends data to an external cloud API."""
    explicit = getattr(provider, "is_cloud", None)
    if isinstance(explicit, bool):
        return explicit
    name = str(getattr(provider, "name", "") or "").strip().lower()
    return name in {"gemini", "groq"}
