import logging
import os
import re
from dataclasses import dataclass
from typing import Any

import yaml
from rapidfuzz import fuzz

from hub.skills.base import skill_registry

logger = logging.getLogger(__name__)

_YAML_PATTERNS_PATH = os.path.join(
    os.path.dirname(os.path.dirname(__file__)),
    "skills",
    "data",
    "patterns.yaml",
)

_COMPILED_YAML_RULES: list[dict[str, Any]] | None = None


@dataclass
class RuleMatch:
    skill_name: str
    params: dict[str, Any]
    explicit_target: str | None
    confidence: float


def load_yaml_patterns(force_reload: bool = False) -> list[dict[str, Any]]:
    global _COMPILED_YAML_RULES
    if _COMPILED_YAML_RULES is not None and not force_reload:
        return _COMPILED_YAML_RULES

    compiled: list[dict[str, Any]] = []
    if not os.path.exists(_YAML_PATTERNS_PATH):
        _COMPILED_YAML_RULES = compiled
        return compiled

    try:
        with open(_YAML_PATTERNS_PATH, encoding="utf-8") as f:
            doc = yaml.safe_load(f) or {}
        for entry in doc.get("rules", []):
            skill = entry.get("skill")
            if not skill:
                continue
            target = entry.get("target")
            confidence = float(entry.get("confidence", 0.92))
            static_params = dict(entry.get("static_params") or {})
            for pat in entry.get("patterns", []):
                compiled.append({
                    "skill": skill,
                    "target": target,
                    "confidence": confidence,
                    "static_params": static_params,
                    "regex": re.compile(pat, re.IGNORECASE),
                })
    except Exception as e:
        logger.warning("Failed loading YAML skill patterns: %s", e)

    _COMPILED_YAML_RULES = compiled
    return compiled


def match_yaml_rules(cleaned: str, explicit_target: str | None) -> RuleMatch | None:
    for rule in load_yaml_patterns():
        m = rule["regex"].search(cleaned)
        if not m:
            continue
        params = dict(rule["static_params"])
        for k, v in m.groupdict().items():
            if v is not None and str(v).strip():
                val: Any = str(v).strip()
                if k in ("level", "value") and str(val).isdigit():
                    val = min(max(int(val), 0), 100)
                params[k] = val
        target = explicit_target or rule["target"]
        return RuleMatch(rule["skill"], params, target, rule["confidence"])
    return None


def extract_explicit_target(text: str) -> tuple[str | None, str]:
    """
    Extract target phrase like 'on my laptop', 'on phone', etc.
    Returns (target, cleaned_text).
    """
    target = None
    cleaned = text

    # PC / Laptop / Windows (EN + Hinglish/Tenglish suffixes)
    pc_match = re.search(
        r"\b(?:(?:on|to)\s+(?:my\s+)?(?:laptop|pc|computer|desktop|windows)|(?:(?:my|naa|mere)\s+)?(?:laptop|pc|computer|desktop|windows)\s+(?:lo|pe|par|mein))\b",
        cleaned,
        re.IGNORECASE,
    )
    if pc_match:
        target = "pc"
        cleaned = cleaned[:pc_match.start()] + cleaned[pc_match.end():]

    # Phone / Mobile / Android (avoid matching "on mobile data" / "on mobile hotspot")
    phone_match = re.search(
        r"\b(?:(?:on|to)\s+(?:my\s+)?(?:phone|mobile|android)(?!\s+(?:data|hotspot)\b)|(?:(?:my|naa|mere)\s+)?(?:phone|mobile|android)\s+(?:lo|pe|par|mein))\b",
        cleaned,
        re.IGNORECASE,
    )
    if phone_match:
        target = "phone"
        cleaned = cleaned[:phone_match.start()] + cleaned[phone_match.end():]

    # Self / this device
    self_match = re.search(r"\b(?:(?:on|to)\s+this\s+device|locally|here)\b", cleaned, re.IGNORECASE)
    if self_match:
        target = "self"
        cleaned = cleaned[:self_match.start()] + cleaned[self_match.end():]

    cleaned = re.sub(r"\s+", " ", cleaned).strip()
    return target, cleaned


def _normalize_spoken_command_noise(text: str) -> str:
    """Normalize common multilingual ASR phonetic slips inside command phrases."""
    out = re.sub(r"[.!?,;]+$", "", text.strip()).strip()
    if not out:
        return ""

    # Normalize Tenglish/Hinglish verb inflections when paired with command actions (e.g. "open chai" -> "open chey")
    out = re.sub(
        r"\b(open|close|lock|call|send|play|pause|stop|mute|unmute|on|off|search|check|set|show|restart|sleep)\s+(?:cheyyi|cheyandi|cheyi|chai|chay|che)\b",
        r"\1 chey",
        out,
        flags=re.IGNORECASE,
    )

    # Whisper frequently hears "WhatsApp" in mixed-language speech as "What's up" / "wats up"
    if re.search(r"\b(?:open|launch|start|send|message|chey|karo|kholo|teruvu|pampu|bhejo|lo|pe|par)\b", out, re.IGNORECASE):
        out = re.sub(
            r"\b(?:what'?s\s+up|whats\s+up|wats\s*up|wats\s*app)\b",
            "WhatsApp",
            out,
            flags=re.IGNORECASE,
        )

    return re.sub(r"\s+", " ", out).strip()


def match_rules(text: str) -> RuleMatch | None:
    raw_text = _normalize_spoken_command_noise(text)
    if not raw_text:
        return None

    explicit_target, cleaned = extract_explicit_target(raw_text)
    lower = cleaned.lower().strip()

    # Phase 7 & 8 declarative YAML rules (checked before generic open_app/send_file/find_file)
    yaml_match = match_yaml_rules(cleaned, explicit_target)
    if yaml_match is not None:
        return yaml_match

    # 1. lock_device
    lock_m = re.search(r"^(?:please\s+)?lock(?:\s+(?:the|my))?(?:\s+([a-zA-Z0-9_\-]+))?$", lower)
    if lock_m:
        target_token = lock_m.group(1)
        if target_token and target_token not in ("screen", "device"):
            explicit_target = explicit_target or target_token
        return RuleMatch("lock_device", {}, explicit_target, 0.98)

    # 2. set_volume
    vol_match = re.search(r"(?:set\s+)?(?:the\s+)?volume\s+(?:to\s+)?(\d+)(?:%)?", lower)
    if vol_match:
        val = int(vol_match.group(1))
        return RuleMatch("set_volume", {"level": min(max(val, 0), 100)}, explicit_target, 0.95)

    vol_plain = re.search(r"^(?:set\s+)?volume$", lower)
    if vol_plain:
        return RuleMatch("set_volume", {}, explicit_target, 0.85)

    # 3. open_app (EN + Hinglish/Tenglish e.g. "WhatsApp open chey", "Spotify kholo", "launch VS Code")
    open_match = re.search(
        r"^(?:(?:please|can\s+you|could\s+you)\s+)?(?:(?:open(?:\s+up)?|launch|start|run)(?:\s+(?:the\s+)?app)?\s+([a-zA-Z0-9_\-\.\s\+]+?)(?:\s+(?:app|chey|cheyyi|cheyandi|karo))?|(?:kholo)\s+([a-zA-Z0-9_\-\.\s\+]+?)|([a-zA-Z0-9_\-\.\s\+]+?)\s+(?:app\s+)?(?:open\s+(?:chey|cheyyi|cheyandi|cheyi|chai|chay|karo)|teruvu|kholo))$",
        cleaned,
        re.IGNORECASE,
    )
    if open_match:
        raw_app = open_match.group(1) or open_match.group(2) or open_match.group(3) or ""
        app_name = re.sub(r"[.!?,;:]+$", "", raw_app).strip()
        app_name = re.sub(r"\s+app$", "", app_name, flags=re.IGNORECASE).strip()
        lower_app = app_name.lower()
        if (
            app_name
            and lower_app not in ["flashlight", "alarm", "reminder"]
            and not lower_app.endswith((" folder", " directory"))
            and "://" not in lower_app
        ):
            return RuleMatch("open_app", {"app_name": app_name}, explicit_target, 0.92)

    # 4. toggle_flashlight
    if re.search(r"(?:turn\s+on|enable)\s+(?:the\s+)?flashlight", lower) or lower == "flashlight on":
        return RuleMatch("toggle_flashlight", {"state": "on"}, explicit_target or "phone", 0.95)
    if re.search(r"(?:turn\s+off|disable)\s+(?:the\s+)?flashlight", lower) or lower == "flashlight off":
        return RuleMatch("toggle_flashlight", {"state": "off"}, explicit_target or "phone", 0.95)
    if "flashlight" in lower:
        return RuleMatch("toggle_flashlight", {"state": "toggle"}, explicit_target or "phone", 0.90)

    # 5. set_alarm
    alarm_match = re.search(r"(?:set\s+(?:an?\s+)?)?alarm\s+(?:for|at)\s+(.+)$", cleaned, re.IGNORECASE)
    if alarm_match:
        alarm_time = alarm_match.group(1).strip()
        return RuleMatch("set_alarm", {"time": alarm_time}, explicit_target or "phone", 0.95)
    wake_match = re.search(r"wake\s+me\s+up\s+at\s+(.+)$", cleaned, re.IGNORECASE)
    if wake_match:
        alarm_time = wake_match.group(1).strip()
        return RuleMatch("set_alarm", {"time": alarm_time}, explicit_target or "phone", 0.95)
    if lower == "set alarm" or lower == "set an alarm":
        return RuleMatch("set_alarm", {}, explicit_target or "phone", 0.85)

    # 6. set_reminder
    rem_match = re.search(r"remind\s+me\s+to\s+(.+?)(?:\s+(?:at|on|in)\s+(.+))?$", cleaned, re.IGNORECASE)
    if rem_match:
        title = rem_match.group(1).strip()
        t = rem_match.group(2).strip() if rem_match.group(2) else None
        return RuleMatch("set_reminder", {"title": title, "time": t}, explicit_target, 0.92)
    rem_plain = re.search(r"^(?:set\s+(?:a\s+)?)?reminder(?:\s+to\s+(.+))?$", cleaned, re.IGNORECASE)
    if rem_plain:
        title = rem_plain.group(1).strip() if rem_plain.group(1) else ""
        params = {"title": title} if title else {}
        return RuleMatch("set_reminder", params, explicit_target, 0.85)

    # 7. send_message
    msg_match1 = re.search(
        r"^(?:please\s+)?send\s+(?:a\s+)?message\s+to\s+([a-zA-Z0-9_\-\+\.\s]+?)\s+(?:saying|that)\s+(.+)$",
        cleaned,
        re.IGNORECASE,
    )
    if msg_match1:
        recipient = msg_match1.group(1).strip()
        body = msg_match1.group(2).strip()
        return RuleMatch("send_message", {"recipient": recipient, "message": body, "app": "whatsapp"}, explicit_target or "phone", 0.95)

    msg_match2 = re.search(r"(?:whatsapp|message)\s+([a-zA-Z0-9_\-\+]+)\s+(?:saying\s+)?(.+)$", cleaned, re.IGNORECASE)
    if msg_match2:
        recipient = msg_match2.group(1).strip()
        body = msg_match2.group(2).strip()
        return RuleMatch("send_message", {"recipient": recipient, "message": body, "app": "whatsapp"}, explicit_target or "phone", 0.92)

    msg_incomplete = re.search(r"^send\s+(?:a\s+)?message(?:\s+to\s+([a-zA-Z0-9_\-\+\.\s]+))?$", cleaned, re.IGNORECASE)
    if msg_incomplete:
        recipient = msg_incomplete.group(1).strip() if msg_incomplete.group(1) else ""
        params = {"recipient": recipient} if recipient else {}
        return RuleMatch("send_message", params, explicit_target or "phone", 0.85)

    # 8. send_file
    send_file_m = re.search(r"^(?:send|transfer|share)\s+(?:the\s+)?(?:file\s+)?([a-zA-Z0-9_\-\.\s]+)$", cleaned, re.IGNORECASE)
    if send_file_m:
        query = send_file_m.group(1).strip()
        if not query.startswith("message") and not query.startswith("a message"):
            return RuleMatch("send_file", {"query": query}, explicit_target, 0.94)

    # 9. find_file
    find_file_m = re.search(r"^(?:find|search\s+for|locate)\s+(?:the\s+)?(?:file\s+)?([a-zA-Z0-9_\-\.\s]+)$", cleaned, re.IGNORECASE)
    if find_file_m:
        query = find_file_m.group(1).strip()
        return RuleMatch("find_file", {"query": query}, explicit_target, 0.92)

    # 10. copy_to_device
    copy_m = re.search(r"^copy\s+(?:this|that|clipboard)(?:\s+(?:content|text))?$", cleaned, re.IGNORECASE)
    if copy_m or cleaned.lower() in ("copy this", "copy that", "copy clipboard"):
        return RuleMatch("copy_to_device", {"text": ""}, explicit_target, 0.95)

    # 11. paste_from_device
    paste_m = re.search(r"^paste(?:\s+(?:what(?:'s|\s+is)\s+on|from))?$", cleaned, re.IGNORECASE)
    if paste_m or cleaned.lower().startswith("paste"):
        return RuleMatch("paste_from_device", {}, explicit_target, 0.95)

    # 12. continue_on_device
    handover_m = re.search(r"^continue(?:\s+this)?(?:\s+session|\s+task|\s+chat)?$", cleaned, re.IGNORECASE)
    if handover_m or "continue this" in cleaned.lower():
        return RuleMatch("continue_on_device", {"context_type": "conversation"}, explicit_target or "pc", 0.96)

    # 13. remember
    rem_m = re.search(r"^remember\s+(?:that\s+)?(.+)$", cleaned, re.IGNORECASE)
    if rem_m:
        text_val = rem_m.group(1).strip()
        return RuleMatch("remember", {"text": text_val}, explicit_target, 0.96)

    # 14. recall
    recall_m = re.search(r"^(?:what\s+did\s+i\s+(?:tell|say\s+to)\s+you\s+about|recall)\s+(.+)$", cleaned, re.IGNORECASE)
    if recall_m:
        q_val = recall_m.group(1).strip()
        return RuleMatch("recall", {"query": q_val}, explicit_target, 0.95)

    # 15. forget
    forget_m = re.search(r"^forget\s+(.+)$", cleaned, re.IGNORECASE)
    if forget_m:
        q_val = forget_m.group(1).strip()
        return RuleMatch("forget", {"query": q_val}, explicit_target, 0.96)

    # 16. list_preferences
    if re.search(r"^(?:list|show|view)\s+(?:all\s+)?(?:my\s+)?preferences$", cleaned, re.IGNORECASE):
        return RuleMatch("list_preferences", {}, explicit_target, 0.95)

    # 17. run_routine
    routine_m = re.search(r"^(?:run|start|execute)\s+routine\s+([a-zA-Z0-9_\-\s]+)$", cleaned, re.IGNORECASE)
    if routine_m:
        r_name = routine_m.group(1).strip()
        return RuleMatch("run_routine", {"name": r_name}, explicit_target, 0.95)

    # RapidFuzz fallback against skill names / aliases
    best_skill = None
    best_score = 0.0
    for skill in skill_registry.list_all():
        score = fuzz.ratio(lower, skill.name.replace("_", " "))
        if score > best_score:
            best_score = score
            best_skill = skill.name

    if best_skill and best_score >= 80:
        return RuleMatch(best_skill, {}, explicit_target, best_score / 100.0)

    return None
