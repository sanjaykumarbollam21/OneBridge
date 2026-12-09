import logging
import re
from dataclasses import dataclass, field
from typing import Any

from hub.config import settings
from hub.intent.llm_router import is_multi_step_request, llm_router
from hub.intent.rules import RuleMatch, extract_explicit_target, match_rules
from hub.skills.base import Skill, skill_registry

logger = logging.getLogger(__name__)

PLATFORM_MAP = {
    "pc": "windows",
    "laptop": "windows",
    "computer": "windows",
    "windows": "windows",
    "phone": "android",
    "mobile": "android",
    "android": "android"
}

@dataclass
class ResolvedIntent:
    skill: Skill
    params: dict[str, Any]
    target_platform: str
    target_device: str  # "windows", "android", "self", or device_id
    confidence: float
    missing_slots: list[str] = field(default_factory=list)
    requires_confirmation: bool = False
    confirmation_level: str = "none"
    error: str | None = None

def resolve_target_platform(
    explicit_target: str | None,
    default_target: str,
    sender_platform: str,
    user_id: str | None = None,
    skill_name: str | None = None
) -> str:
    """
    Target resolution priority:
    1. Explicit target wins (checked against user device aliases)
    2. User's preferred default target for this skill
    3. Skill's default_target
    4. Sender device platform
    """
    if explicit_target and user_id:
        try:
            from hub.personalization.store import preference_store
            alias = preference_store.get_device_alias(user_id, explicit_target)
            if alias:
                explicit_target = alias
        except Exception:
            pass

    if explicit_target:
        norm = explicit_target.lower().strip()
        if norm in PLATFORM_MAP:
            return PLATFORM_MAP[norm]
        if norm == "self":
            return sender_platform.lower()
        return norm

    # User preferred default target for skill
    if user_id and skill_name:
        try:
            from hub.personalization.store import preference_store
            pref_target = preference_store.get_default_target_for_skill(user_id, skill_name)
            if pref_target:
                norm = pref_target.lower().strip()
                if norm in PLATFORM_MAP:
                    return PLATFORM_MAP[norm]
                return norm
        except Exception:
            pass

    if default_target:
        norm = default_target.lower().strip()
        if norm in PLATFORM_MAP:
            return PLATFORM_MAP[norm]
        if norm == "self":
            return sender_platform.lower()
        return norm

    return sender_platform.lower()

class IntentResolver:
    async def resolve(
        self,
        text: str,
        sender_platform: str = "android",
        sender_device_id: str | None = None,
        context_intent: ResolvedIntent | None = None,
        user_id: str | None = None
    ) -> list[ResolvedIntent]:
        raw_text = text.strip()
        if not raw_text:
            return []

        # Check if query matches a saved routine name
        if user_id:
            try:
                from hub.personalization.store import preference_store
                clean_routine_name = re.sub(r"^(?:run|start|execute)\s+", "", raw_text, flags=re.IGNORECASE).strip().lower()
                routine = preference_store.get_routine(user_id, clean_routine_name)
                if routine:
                    plan = []
                    for s in routine.get("steps", []):
                        sk = skill_registry.get(s.get("skill"))
                        if sk:
                            t_plat = resolve_target_platform(
                                explicit_target=s.get("target"),
                                default_target=sk.default_target,
                                sender_platform=sender_platform,
                                user_id=user_id,
                                skill_name=sk.name
                            )
                            plan.append(self._build_resolved_intent(
                                skill=sk,
                                params=dict(s.get("params", {})),
                                target_platform=t_plat,
                                target_device=t_plat,
                                confidence=1.0,
                                user_id=user_id,
                            ))
                    if plan:
                        logger.info(
                            "Intent route=routine skill=%s confidence=%.2f text_len=%d",
                            plan[0].skill.name,
                            plan[0].confidence,
                            len(raw_text),
                        )
                        return plan
            except Exception as e:
                logger.debug(f"Error checking routine match: {e}")

        # Check follow-up context e.g. "do the same on my laptop", "again on windows"
        if context_intent and re.search(r"\b(?:do\s+the\s+same|same\s+thing|again|repeat)\b", raw_text, re.IGNORECASE):
            explicit_target, _ = extract_explicit_target(raw_text)
            target_platform = resolve_target_platform(
                explicit_target=explicit_target,
                default_target=context_intent.skill.default_target,
                sender_platform=sender_platform,
                user_id=user_id,
                skill_name=context_intent.skill.name
            )
            logger.info(
                "Intent route=context skill=%s confidence=%.2f text_len=%d",
                context_intent.skill.name,
                0.95,
                len(raw_text),
            )
            return [
                self._build_resolved_intent(
                    skill=context_intent.skill,
                    params=dict(context_intent.params),
                    target_platform=target_platform,
                    target_device=explicit_target or context_intent.skill.default_target,
                    confidence=0.95,
                    user_id=user_id,
                )
            ]

        # Multi-step requests bypass single rule match
        if not is_multi_step_request(raw_text):
            # 1. Rules first
            rule_match: RuleMatch | None = match_rules(raw_text)
            if rule_match and rule_match.confidence >= settings.INTENT_CONFIDENCE_THRESHOLD:
                skill = skill_registry.get(rule_match.skill_name)
                if skill:
                    params = dict(rule_match.params)
                    # Apply app and contact preferences
                    if user_id:
                        try:
                            from hub.personalization.store import preference_store
                            if skill.name == "open_app" and "app_name" in params:
                                pref_app = preference_store.get_preferred_app(user_id, params["app_name"])
                                if pref_app:
                                    params["app_name"] = pref_app
                            elif skill.name in ("send_message", "send_sms", "send_whatsapp", "make_call") and "recipient" in params:
                                pref_contact = preference_store.get_contact_nickname(user_id, params["recipient"])
                                if pref_contact:
                                    params["recipient"] = pref_contact
                        except Exception:
                            pass

                    target_platform = resolve_target_platform(
                        explicit_target=rule_match.explicit_target,
                        default_target=skill.default_target,
                        sender_platform=sender_platform,
                        user_id=user_id,
                        skill_name=skill.name
                    )
                    intent = self._build_resolved_intent(
                        skill=skill,
                        params=params,
                        target_platform=target_platform,
                        target_device=target_platform,
                        confidence=rule_match.confidence,
                        user_id=user_id,
                    )
                    logger.info(
                        "Intent route=rules skill=%s confidence=%.2f text_len=%d",
                        skill.name,
                        rule_match.confidence,
                        len(raw_text),
                    )
                    return [intent]

        # 2. LLM fallback
        logger.info("Intent route=llm_fallback text_len=%d", len(raw_text))
        llm_steps = await llm_router.parse_intent(raw_text)
        if not llm_steps:
            # Fall back to best rule match if available
            rule_match = match_rules(raw_text)
            if rule_match:
                skill = skill_registry.get(rule_match.skill_name)
                if skill:
                    target_platform = resolve_target_platform(
                        explicit_target=rule_match.explicit_target,
                        default_target=skill.default_target,
                        sender_platform=sender_platform,
                        user_id=user_id,
                        skill_name=skill.name
                    )
                    logger.info(
                        "Intent route=rules_fallback skill=%s confidence=%.2f text_len=%d",
                        skill.name,
                        rule_match.confidence,
                        len(raw_text),
                    )
                    return [
                        self._build_resolved_intent(
                            skill=skill,
                            params=rule_match.params,
                            target_platform=target_platform,
                            target_device=target_platform,
                            confidence=rule_match.confidence,
                            user_id=user_id,
                        )
                    ]
            return []

        resolved_plan = []
        for step in llm_steps:
            skill_name = step.get("skill")
            skill = skill_registry.get(skill_name) if skill_name else None
            if not skill:
                continue

            params = step.get("params", {})
            explicit_target = step.get("target")
            confidence = float(step.get("confidence", 0.8))

            target_platform = resolve_target_platform(
                explicit_target=explicit_target,
                default_target=skill.default_target,
                sender_platform=sender_platform,
                user_id=user_id,
                skill_name=skill.name
            )

            intent = self._build_resolved_intent(
                skill=skill,
                params=params,
                target_platform=target_platform,
                target_device=target_platform,
                confidence=confidence,
                user_id=user_id,
            )
            logger.info(
                "Intent route=llm skill=%s confidence=%.2f text_len=%d",
                skill.name,
                confidence,
                len(raw_text),
            )
            resolved_plan.append(intent)


        return resolved_plan

    def _build_resolved_intent(
        self,
        skill: Skill,
        params: dict[str, Any],
        target_platform: str,
        target_device: str,
        confidence: float,
        user_id: str | None = None,
    ) -> ResolvedIntent:
        # Check platform support
        error = None
        if target_platform not in [p.lower() for p in skill.supported_platforms]:
            error = f"Platform '{target_platform}' does not support skill '{skill.name}'"

        # Check missing slots
        missing_slots = skill.get_missing_fields(params) if not error else []

        conf_level = skill.confirmation
        if hasattr(skill, "get_confirmation_level"):
            ctx_params = dict(params)
            if user_id:
                ctx_params["_user_id"] = user_id
            conf_level = skill.get_confirmation_level(ctx_params)
        elif skill.name == "forget":
            q = str(params.get("query", "")).lower()
            if "everything" in q or "all" in q:
                conf_level = "hard"

        requires_confirm = conf_level in ("soft", "hard")

        return ResolvedIntent(
            skill=skill,
            params=params,
            target_platform=target_platform,
            target_device=target_device,
            confidence=confidence,
            missing_slots=missing_slots,
            requires_confirmation=requires_confirm,
            confirmation_level=conf_level,
            error=error
        )

intent_resolver = IntentResolver()
