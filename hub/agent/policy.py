from typing import Any, Literal

from hub.skills.base import Skill, skill_registry

RiskTier = Literal["read_only", "reversible", "irreversible"]

RISK_ORDER: dict[RiskTier, int] = {
    "read_only": 0,
    "reversible": 1,
    "irreversible": 2,
}

READ_ONLY_SKILLS: frozenset[str] = frozenset({
    "get_battery",
    "read_notifications",
    "find_file",
    "recall",
    "list_preferences",
    "paste_from_device",
    "web_search",
})

REVERSIBLE_SKILLS: frozenset[str] = frozenset({
    "set_volume",
    "toggle_dnd",
    "toggle_flashlight",
    "quick_settings",
    "media_control",
    "open_app",
    "open_website",
    "navigate_to",
    "continue_on_device",
    "remember",
    "create_routine",
    "dismiss_notification",
    "copy_to_device",
    "set_alarm",
    "set_reminder",
    "set_timer",
    "add_calendar_event",
})

IRREVERSIBLE_SKILLS: frozenset[str] = frozenset({
    "send_sms",
    "send_whatsapp",
    "send_message",
    "reply_to_notification",
    "make_call",
    "answer_call",
    "reject_call",
    "send_file",
    "lock_device",
    "clear_notifications",
    "forget",
    "delete_routine",
})

_READ_ONLY_PC_OPS: frozenset[str] = frozenset({
    "disk_usage",
    "battery_status",
    "list_processes",
})

_IRREVERSIBLE_PC_OPS: frozenset[str] = frozenset({
    "shutdown",
    "restart",
    "sleep",
    "sleep_display",
})


def classify_skill_risk(
    skill_name: str,
    params: dict[str, Any] | None = None,
    skill: Skill | None = None,
) -> RiskTier:
    """
    Classify a skill invocation into one of three risk tiers:
    'read_only', 'reversible', or 'irreversible'.
    """
    name = (skill_name or "").strip().lower()
    safe_params = params or {}
    resolved_skill = skill if skill is not None else skill_registry.get(name)

    if resolved_skill is not None:
        if hasattr(resolved_skill, "get_confirmation_level"):
            try:
                if resolved_skill.get_confirmation_level(safe_params) == "hard":
                    return "irreversible"
            except Exception:
                return "irreversible"
        elif getattr(resolved_skill, "confirmation", "none") == "hard":
            return "irreversible"

    if name == "pc_file_and_system":
        op = str(safe_params.get("operation") or "").strip().lower()
        if op in _READ_ONLY_PC_OPS:
            return "read_only"
        if op in _IRREVERSIBLE_PC_OPS:
            return "irreversible"
        return "reversible"

    if name in READ_ONLY_SKILLS:
        return "read_only"
    if name in IRREVERSIBLE_SKILLS:
        return "irreversible"
    if name in REVERSIBLE_SKILLS:
        return "reversible"

    # Fail-safe default for unrecognized mutations
    return "irreversible"


def higher_risk(a: RiskTier, b: RiskTier) -> RiskTier:
    return a if RISK_ORDER[a] >= RISK_ORDER[b] else b


def resolve_effective_confirmation(
    skill: Skill,
    params: dict[str, Any],
    user_id: str | None = None,
) -> tuple[bool, str]:
    """
    Preserve existing skill & confirmation-gate policy without ever weakening it.
    """
    conf_level = getattr(skill, "confirmation", "none")
    if hasattr(skill, "get_confirmation_level"):
        ctx_params = dict(params)
        if user_id:
            ctx_params["_user_id"] = user_id
        conf_level = skill.get_confirmation_level(ctx_params)
    elif skill.name == "forget":
        query_val = str(params.get("query", "")).lower()
        if "everything" in query_val or "all" in query_val:
            conf_level = "hard"

    requires_confirm = conf_level in ("soft", "hard")
    return requires_confirm, conf_level
