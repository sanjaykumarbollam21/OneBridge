import logging
import re
import time
from dataclasses import dataclass, field
from typing import Any

from hub.config import settings
from hub.intent.resolver import ResolvedIntent, intent_resolver

logger = logging.getLogger(__name__)

SLOT_QUESTIONS = {
    "recipient": "Who would you like to send the message to?",
    "message": "What would you like the message to say?",
    "text": "What would you like the SMS to say?",
    "reply_text": "What reply would you like to send?",
    "level": "What volume level (0 to 100) would you like to set?",
    "time": "What time would you like to set it for?",
    "duration": "How long should I set the timer for?",
    "title": "What should the reminder be for?",
    "app_name": "Which app would you like to open?",
    "destination": "Where would you like to navigate to?",
    "query": "What would you like me to search for?",
}


def build_contact_disambiguation_prompt(contact_name: str, number: str) -> str:
    from hub.skills.sms import format_last4
    return f"Did you mean {contact_name} (ending in {format_last4(number)})? Say yes or no."

@dataclass
class DialogTurnResult:
    type: str  # "ready", "clarify", "confirm_request", "error", "unknown"
    intent: ResolvedIntent | None = None
    plan: list[ResolvedIntent] = field(default_factory=list)
    question: str | None = None
    missing_slots: list[str] = field(default_factory=list)
    error: str | None = None
    message: str | None = None

@dataclass
class UserDialogState:
    user_id: str
    turns: list[dict[str, Any]] = field(default_factory=list)
    pending_intent: ResolvedIntent | None = None
    pending_plan: list[ResolvedIntent] = field(default_factory=list)
    pending_since: float = 0.0
    last_resolved_intent: ResolvedIntent | None = None

    def add_turn(self, role: str, text: str):
        self.turns.append({
            "role": role,
            "text": text,
            "timestamp": time.time()
        })
        # Keep last 20 turns
        if len(self.turns) > 20:
            self.turns = self.turns[-20:]

    def is_pending_expired(self, timeout: float = settings.SLOT_FILLING_TIMEOUT_SECONDS) -> bool:
        if not self.pending_intent:
            return True
        return (time.time() - self.pending_since) > timeout

    def clear_pending(self):
        self.pending_intent = None
        self.pending_plan = []
        self.pending_since = 0.0

class DialogManager:
    def __init__(self):
        self._states: dict[str, UserDialogState] = {}

    def get_state(self, user_id: str) -> UserDialogState:
        if user_id not in self._states:
            self._states[user_id] = UserDialogState(user_id=user_id)
        return self._states[user_id]

    def _fill_slot_from_reply(self, slot: str, reply: str) -> Any:
        cleaned = reply.strip()
        if slot == "level":
            match = re.search(r"\b(\d+)\b", cleaned)
            if match:
                return int(match.group(1))
        elif slot == "recipient":
            # Strip "to ", "message "
            cleaned = re.sub(r"^(?:to|message|send to)\s+", "", cleaned, flags=re.IGNORECASE)
            # If user said "Alice saying hello"
            parts = re.split(r"\s+saying\s+", cleaned, flags=re.IGNORECASE)
            return parts[0].strip()
        return cleaned

    async def process_user_text(
        self,
        user_id: str,
        text: str,
        sender_platform: str = "android",
        sender_device_id: str | None = None
    ) -> DialogTurnResult:
        state = self.get_state(user_id)
        state.add_turn("user", text)

        # 1. Check if there is an active, unexpired pending intent waiting for slot filling
        if state.pending_intent and not state.is_pending_expired():
            pending = state.pending_intent
            missing = pending.skill.get_missing_fields(pending.params)

            if missing:
                current_slot = missing[0]
                extracted_val = self._fill_slot_from_reply(current_slot, text)
                pending.params[current_slot] = extracted_val

                # If user said "Alice saying I'll be late", also check if message/text was provided
                if current_slot == "recipient":
                    match_msg = re.search(r"\s+saying\s+(.+)$", text, re.IGNORECASE)
                    if match_msg:
                        msg_val = match_msg.group(1).strip()
                        if "message" in missing:
                            pending.params["message"] = msg_val
                        if "text" in missing:
                            pending.params["text"] = msg_val

                # Re-check remaining missing slots
                remaining_missing = pending.skill.get_missing_fields(pending.params)
                pending.missing_slots = remaining_missing

                if remaining_missing:
                    next_slot = remaining_missing[0]
                    question = SLOT_QUESTIONS.get(next_slot, f"Please provide the {next_slot}.")
                    state.add_turn("assistant", question)
                    return DialogTurnResult(
                        type="clarify",
                        intent=pending,
                        question=question,
                        missing_slots=remaining_missing
                    )
                else:
                    # All slots filled!
                    completed_intent = pending
                    plan = [completed_intent] + state.pending_plan
                    state.clear_pending()
                    state.last_resolved_intent = completed_intent

                    return DialogTurnResult(
                        type="ready",
                        intent=completed_intent,
                        plan=plan
                    )
        else:
            state.clear_pending()

        # 2. Fresh intent resolution
        resolved_plan = await intent_resolver.resolve(
            text=text,
            sender_platform=sender_platform,
            sender_device_id=sender_device_id,
            context_intent=state.last_resolved_intent,
            user_id=user_id
        )

        if not resolved_plan:
            msg = "I didn't understand that command."
            state.add_turn("assistant", msg)
            return DialogTurnResult(type="unknown", message=msg)

        first_intent = resolved_plan[0]

        # Check for platform support errors
        if first_intent.error:
            state.add_turn("assistant", first_intent.error)
            return DialogTurnResult(
                type="error",
                error=first_intent.error,
                intent=first_intent
            )

        # Check for missing required slots
        if first_intent.missing_slots:
            state.pending_intent = first_intent
            state.pending_plan = resolved_plan[1:]
            state.pending_since = time.time()

            first_missing = first_intent.missing_slots[0]
            question = SLOT_QUESTIONS.get(first_missing, f"Please specify the {first_missing}.")
            state.add_turn("assistant", question)

            return DialogTurnResult(
                type="clarify",
                intent=first_intent,
                question=question,
                missing_slots=first_intent.missing_slots
            )

        state.last_resolved_intent = first_intent
        return DialogTurnResult(
            type="ready",
            intent=first_intent,
            plan=resolved_plan
        )

dialog_manager = DialogManager()
