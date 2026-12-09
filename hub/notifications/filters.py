import re

# Hard-blocked security & financial package patterns (never mirrored even if requested)
HARD_BLOCKED_PACKAGES: set[str] = {
    "com.google.android.apps.authenticator2",
    "com.authy.authy",
    "com.azure.authenticator",
    "com.microsoft.authenticator",
    "org.fedorahosted.freeotp",
    "com.twofasapp",
    "com.bitwarden.authenticator",
    "com.phonepe.app",
    "net.one97.paytm",
    "com.google.android.apps.nbu.paisa.user",
    "in.org.npci.upiapp",
    "com.dreamplug.androidapp",
    "com.sbi.lotusintouch",
    "com.snapwork.hdfc",
    "com.csam.icici.bank.imobile",
    "com.axis.mobile",
    "com.msf.kbank.mobile",
}

HARD_BLOCKED_KEYWORDS: tuple[str, ...] = (
    "authenticator",
    "bank",
    "banking",
    "upi",
    "wallet",
    "passbook",
    "trading",
)

# Default opt-in messaging packages users commonly allow when enabling mirroring
DEFAULT_SUGGESTED_ALLOWLIST: list[str] = [
    "com.whatsapp",
    "com.google.android.apps.messaging",
    "org.telegram.messenger",
    "org.thoughtcrime.securesms",
    "com.Slack",
]

OTP_PATTERNS: tuple[re.Pattern[str], ...] = (
    re.compile(r"\b(?:otp|one[- ]time\s*(?:password|passcode|pin|code)|verification\s*code|auth(?:entication)?\s*code)\b", re.IGNORECASE),
    re.compile(r"\b(?:use|enter|is|code[:\s]+)\s*\d{4,8}\b", re.IGNORECASE),
    re.compile(r"\b\d{4,8}\s+(?:is\s+your|to\s+verify|for\s+verification)\b", re.IGNORECASE),
    re.compile(r"\bdo\s+not\s+share\s+(?:this|your)\s+(?:otp|code|pin)\b", re.IGNORECASE),
)


class NotificationFilter:
    """
    Default-deny notification filter with hard-blocked banking/authenticator exclusions
    and OTP/2FA content filtering.
    """

    def __init__(self):
        # user_id -> set of explicitly allowed Android package names
        self._allowlists: dict[str, set[str]] = {}

    def get_allowlist(self, user_id: str) -> list[str]:
        return sorted(self._allowlists.get(user_id, set()))

    def set_allowlist(self, user_id: str, packages: list[str]) -> list[str]:
        cleaned: set[str] = set()
        for pkg in packages:
            p = (pkg or "").strip()
            if p and not self.is_hard_blocked_package(p):
                cleaned.add(p)
        self._allowlists[user_id] = cleaned
        return sorted(cleaned)

    def allow_package(self, user_id: str, package_name: str) -> bool:
        p = (package_name or "").strip()
        if not p or self.is_hard_blocked_package(p):
            return False
        self._allowlists.setdefault(user_id, set()).add(p)
        return True

    def remove_package(self, user_id: str, package_name: str) -> bool:
        pkgs = self._allowlists.get(user_id)
        if not pkgs or package_name not in pkgs:
            return False
        pkgs.discard(package_name)
        return True

    def clear_user(self, user_id: str) -> None:
        self._allowlists.pop(user_id, None)

    @staticmethod
    def is_hard_blocked_package(package_name: str) -> bool:
        lower = (package_name or "").strip().lower()
        if not lower:
            return True
        if lower in {p.lower() for p in HARD_BLOCKED_PACKAGES}:
            return True
        return any(kw in lower for kw in HARD_BLOCKED_KEYWORDS)

    @staticmethod
    def contains_otp(title: str, body: str) -> bool:
        combined = f"{title or ''} {body or ''}".strip()
        if not combined:
            return False
        return any(pat.search(combined) for pat in OTP_PATTERNS)

    def should_mirror(self, user_id: str, package_name: str, title: str = "", body: str = "") -> tuple[bool, str]:
        pkg = (package_name or "").strip()
        if not pkg:
            return False, "invalid"
        if self.is_hard_blocked_package(pkg):
            return False, "blocked_app"
        allowed = self._allowlists.get(user_id, set())
        if pkg not in allowed:
            return False, "not_allowlisted"
        if self.contains_otp(title, body):
            return False, "otp"
        return True, "ok"


notification_filter = NotificationFilter()
