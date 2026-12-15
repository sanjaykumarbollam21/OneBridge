import re
import uuid
from dataclasses import dataclass, field
from typing import Any

from hub.agent.policy import (
    RiskTier,
    classify_skill_risk,
    higher_risk,
    resolve_effective_confirmation,
)
from hub.agent.undo import undo_registry
from hub.intent.llm_router import is_multi_step_request
from hub.intent.resolver import ResolvedIntent, intent_resolver, resolve_target_platform
from hub.intent.rules import match_rules
from hub.llm import llm_orchestrator
from hub.security.redaction import redact_outbound_text
from hub.skills.base import skill_registry

_CLAUSE_SPLIT_RE = re.compile(
    r"\s*(?:;\s*|\b(?:and\s+then|and\s+also|after\s+that|aur\s+phir|tarvata)\b|\bthen\b)\s*",
    re.IGNORECASE,
)
_QUOTED_MESSAGE_RE = re.compile(r"\b(?:saying|texting|messaging|bolna|likho)\b", re.IGNORECASE)


@dataclass
class PlanStep:
    step_index: int
    intent: ResolvedIntent
    risk_tier: RiskTier
    requires_confirmation: bool
    confirmation_level: str
    undoable_expected: bool

    def to_summary_dict(self) -> dict[str, Any]:
        return {
            "step": self.step_index,
            "skill": self.intent.skill.name,
            "target": self.intent.target_device,
            "risk_tier": self.risk_tier,
            "requires_confirmation": self.requires_confirmation,
            "confirmation_level": self.confirmation_level,
            "undoable": self.undoable_expected,
            "error": redact_outbound_text(self.intent.error) if self.intent.error else None,
            "missing_slots": list(self.intent.missing_slots),
        }


@dataclass
class ExecutionPlan:
    plan_id: str
    goal_redacted: str
    steps: list[PlanStep] = field(default_factory=list)
    highest_risk: RiskTier = "read_only"
    requires_confirmation: bool = False
    confirmation_step_indices: list[int] = field(default_factory=list)

    @property
    def intents(self) -> list[ResolvedIntent]:
        return [s.intent for s in self.steps]

    def to_summary_dict(self) -> dict[str, Any]:
        return {
            "plan_id": self.plan_id,
            "goal": self.goal_redacted,
            "highest_risk": self.highest_risk,
            "requires_confirmation": self.requires_confirmation,
            "confirmation_step_indices": list(self.confirmation_step_indices),
            "steps": [s.to_summary_dict() for s in self.steps],
        }


class AgentPlanner:
    """Multi-step planner over existing skill_registry, risk policy, and confirmation gates."""

    def build_plan(
        self,
        intents: list[ResolvedIntent],
        user_id: str | None = None,
        goal: str = "",
    ) -> ExecutionPlan:
        plan_steps: list[PlanStep] = []
        highest: RiskTier = "read_only"
        confirm_indices: list[int] = []

        for idx, intent in enumerate(intents, start=1):
            req_conf, conf_level = resolve_effective_confirmation(
                skill=intent.skill,
                params=intent.params,
                user_id=user_id,
            )
            # Never downgrade an already-gated intent
            if intent.requires_confirmation and not req_conf:
                req_conf = True
                conf_level = intent.confirmation_level

            intent.requires_confirmation = req_conf
            intent.confirmation_level = conf_level

            tier = classify_skill_risk(
                skill_name=intent.skill.name,
                params=intent.params,
                skill=intent.skill,
            )
            highest = higher_risk(highest, tier)
            if req_conf:
                confirm_indices.append(idx)

            plan_steps.append(
                PlanStep(
                    step_index=idx,
                    intent=intent,
                    risk_tier=tier,
                    requires_confirmation=req_conf,
                    confirmation_level=conf_level,
                    undoable_expected=(
                        tier == "reversible" and undo_registry.has_hook(intent.skill.name)
                    ),
                )
            )

        return ExecutionPlan(
            plan_id=f"plan-{uuid.uuid4().hex[:10]}",
            goal_redacted=redact_outbound_text(goal or ""),
            steps=plan_steps,
            highest_risk=highest,
            requires_confirmation=bool(confirm_indices),
            confirmation_step_indices=confirm_indices,
        )

    async def plan_from_text(
        self,
        text: str,
        sender_platform: str = "android",
        sender_device_id: str | None = None,
        context_intent: ResolvedIntent | None = None,
        user_id: str | None = None,
    ) -> ExecutionPlan:
        raw_text = (text or "").strip()
        if not raw_text:
            return self.build_plan([], user_id=user_id, goal="")

        # 1. Try deterministic rule-based multi-step clause splitting when explicit
        #    connectors exist (unless mock LLM is active or text carries quoted body)
        if (
            is_multi_step_request(raw_text)
            and llm_orchestrator.mock_provider is None
            and not _QUOTED_MESSAGE_RE.search(raw_text)
        ):
            clauses = [c.strip() for c in _CLAUSE_SPLIT_RE.split(raw_text) if c and c.strip()]
            if len(clauses) >= 2:
                clause_intents: list[ResolvedIntent] = []
                all_clauses_matched = True
                for clause in clauses:
                    rm = match_rules(clause)
                    sk = skill_registry.get(rm.skill_name) if rm else None
                    if rm is None or sk is None:
                        all_clauses_matched = False
                        break
                    t_plat = resolve_target_platform(
                        explicit_target=rm.explicit_target,
                        default_target=sk.default_target,
                        sender_platform=sender_platform,
                        user_id=user_id,
                        skill_name=sk.name,
                    )
                    clause_intents.append(
                        intent_resolver._build_resolved_intent(
                            skill=sk,
                            params=dict(rm.params),
                            target_platform=t_plat,
                            target_device=t_plat,
                            confidence=rm.confidence,
                            user_id=user_id,
                        )
                    )
                if all_clauses_matched and clause_intents:
                    return self.build_plan(clause_intents, user_id=user_id, goal=raw_text)

        # 2. Standard intent resolver path (routines, context, rules, LLM fallback)
        resolved_intents = await intent_resolver.resolve(
            text=raw_text,
            sender_platform=sender_platform,
            sender_device_id=sender_device_id,
            context_intent=context_intent,
            user_id=user_id,
        )
        return self.build_plan(resolved_intents, user_id=user_id, goal=raw_text)


agent_planner = AgentPlanner()
