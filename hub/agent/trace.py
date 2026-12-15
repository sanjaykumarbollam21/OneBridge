import time
import uuid
from dataclasses import dataclass, field
from typing import Any

from hub.agent.policy import RiskTier
from hub.agent.undo import UndoAction
from hub.security.redaction import redact_outbound_text

_SENSITIVE_PARAM_KEYS: frozenset[str] = frozenset({
    "text",
    "body",
    "message",
    "reply_text",
    "sms_text",
    "phone_number",
    "raw_number",
    "number",
    "recipient",
    "recipient_label",
    "otp",
    "secret",
    "password",
    "token",
    "api_key",
    "fact",
    "content",
    "title",
})


def redact_trace_params(params: dict[str, Any] | None) -> dict[str, Any]:
    """Return a PII-redacted copy of step parameters safe for trace inspection."""
    if not params:
        return {}
    safe: dict[str, Any] = {}
    for key, val in params.items():
        low_key = str(key).strip().lower()
        if low_key in _SENSITIVE_PARAM_KEYS:
            if low_key in ("phone_number", "raw_number", "number"):
                safe[key] = "[REDACTED_PHONE]"
            else:
                safe[key] = "[REDACTED_CONTENT]"
            continue
        if isinstance(val, str):
            safe[key] = redact_outbound_text(val)
        elif isinstance(val, (int, float, bool)) or val is None:
            safe[key] = val
        elif isinstance(val, list):
            safe[key] = [
                redact_outbound_text(item) if isinstance(item, str) else item
                for item in val[:10]
            ]
        else:
            safe[key] = redact_outbound_text(str(val))
    return safe


@dataclass
class TraceStep:
    step_index: int
    skill_name: str
    target_device: str
    risk_tier: RiskTier
    confirmation_level: str
    params_redacted: dict[str, Any]
    status: str  # "pending", "awaiting_confirmation", "ok", "failed", "undone", "skipped"
    outcome: str | None = None
    error_redacted: str | None = None
    undo_action: UndoAction | None = None
    undone: bool = False
    timestamp: float = field(default_factory=time.time)

    def to_public_dict(self) -> dict[str, Any]:
        return {
            "step": self.step_index,
            "skill": self.skill_name,
            "target": self.target_device,
            "risk_tier": self.risk_tier,
            "confirmation_level": self.confirmation_level,
            "params": dict(self.params_redacted),
            "status": self.status,
            "outcome": self.outcome,
            "error": self.error_redacted,
            "undoable": self.undo_action is not None and self.status == "ok" and not self.undone,
            "undo_description": self.undo_action.description if self.undo_action else None,
            "undone": self.undone,
            "timestamp": self.timestamp,
        }


@dataclass
class ExecutionTrace:
    trace_id: str
    user_id: str
    goal_redacted: str
    highest_risk: RiskTier
    status: str = "running"  # "running", "ok", "failed", "awaiting_confirmation", "partially_undone", "undone"
    steps: list[TraceStep] = field(default_factory=list)
    created_at: float = field(default_factory=time.time)
    updated_at: float = field(default_factory=time.time)

    def to_public_dict(self) -> dict[str, Any]:
        return {
            "trace_id": self.trace_id,
            "goal": self.goal_redacted,
            "highest_risk": self.highest_risk,
            "status": self.status,
            "created_at": self.created_at,
            "updated_at": self.updated_at,
            "steps": [s.to_public_dict() for s in self.steps],
        }


class ExecutionTraceStore:
    """Bounded in-memory execution trace store with strict user isolation and PII redaction."""

    def __init__(self, max_traces: int = 200):
        self._max_traces = max_traces
        self._traces: dict[str, ExecutionTrace] = {}
        self._order: list[str] = []

    def create_trace(
        self,
        user_id: str,
        goal: str,
        highest_risk: RiskTier,
    ) -> ExecutionTrace:
        trace_id = f"tr-{uuid.uuid4().hex[:10]}"
        trace = ExecutionTrace(
            trace_id=trace_id,
            user_id=user_id,
            goal_redacted=redact_outbound_text(goal or ""),
            highest_risk=highest_risk,
        )
        self._traces[trace_id] = trace
        self._order.append(trace_id)
        while len(self._order) > self._max_traces:
            oldest = self._order.pop(0)
            self._traces.pop(oldest, None)
        return trace

    def append_step(
        self,
        trace_id: str,
        step_index: int,
        skill_name: str,
        target_device: str,
        risk_tier: RiskTier,
        confirmation_level: str,
        params: dict[str, Any] | None,
        status: str,
        outcome: str | None = None,
        error: str | None = None,
        undo_action: UndoAction | None = None,
    ) -> TraceStep | None:
        trace = self._traces.get(trace_id)
        if not trace:
            return None
        step = TraceStep(
            step_index=step_index,
            skill_name=skill_name,
            target_device=target_device,
            risk_tier=risk_tier,
            confirmation_level=confirmation_level,
            params_redacted=redact_trace_params(params),
            status=status,
            outcome=outcome,
            error_redacted=redact_outbound_text(error) if error else None,
            undo_action=undo_action,
        )
        trace.steps.append(step)
        trace.updated_at = time.time()
        return step

    def set_status(self, trace_id: str, status: str) -> None:
        trace = self._traces.get(trace_id)
        if trace:
            trace.status = status
            trace.updated_at = time.time()

    def get_trace(self, trace_id: str, user_id: str) -> ExecutionTrace | None:
        trace = self._traces.get(trace_id)
        if not trace or trace.user_id != user_id:
            return None
        return trace

    def list_traces(self, user_id: str, limit: int = 20) -> list[ExecutionTrace]:
        matching = [
            self._traces[tid]
            for tid in reversed(self._order)
            if tid in self._traces and self._traces[tid].user_id == user_id
        ]
        return matching[:max(1, limit)]

    def clear(self) -> None:
        self._traces.clear()
        self._order.clear()


execution_trace_store = ExecutionTraceStore()
