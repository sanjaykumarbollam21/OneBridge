import time
import uuid
from dataclasses import dataclass, field

from hub.config import settings
from hub.intent.resolver import ResolvedIntent


@dataclass
class PendingConfirmation:
    id: str
    user_id: str
    sender_device_id: str
    intent: ResolvedIntent
    remaining_plan: list[ResolvedIntent] = field(default_factory=list)
    created_at: float = field(default_factory=time.time)
    expires_at: float = 0.0
    status: str = "pending"  # "pending", "confirmed", "cancelled", "expired"
    prompt: str = ""

def generate_prompt_for_intent(intent: ResolvedIntent) -> str:
    skill_name = intent.skill.name
    params = intent.params
    target = intent.target_device

    if skill_name == "lock_device":
        return f"Confirm: Lock {target} screen?"
    elif skill_name == "send_message":
        recipient = params.get("recipient", "contact")
        msg = params.get("message", "")
        return f"Confirm sending {params.get('app', 'message')} to {recipient}: \"{msg}\"?"
    elif skill_name == "send_sms":
        from hub.skills.sms import format_last4
        label = params.get("recipient_label") or params.get("recipient") or "contact"
        number = params.get("number") or params.get("recipient") or ""
        last4 = format_last4(number)
        text = params.get("text") or ""
        target_str = (
            f"{label} (ending in {last4})"
            if label and label != number and last4 != "unknown"
            else (f"number ending in {last4}" if last4 != "unknown" else label)
        )
        if intent.confirmation_level == "soft":
            return f'Send SMS to {target_str}: "{text}". Confirm, or say cancel within 3 seconds.'
        return f'Confirm sending SMS to {target_str}: "{text}"?'
    elif skill_name == "make_call":
        from hub.skills.sms import format_last4
        recipient = params.get("recipient", "contact")
        last4 = format_last4(params.get("number") or recipient)
        suffix = f" (ending in {last4})" if last4 != "unknown" and last4 != recipient else ""
        return f"Confirm calling {recipient}{suffix}?"
    elif skill_name == "send_whatsapp":
        recipient = params.get("recipient", "contact")
        msg = params.get("message", "")
        return f'Confirm sending WhatsApp message to {recipient}: "{msg}"?'
    elif skill_name == "add_calendar_event":
        title = params.get("title", "event")
        start_time = params.get("start_time", "")
        return f"Add calendar event '{title}' at {start_time}? Say cancel within 3 seconds to undo."
    elif skill_name == "pc_file_and_system":
        op = params.get("operation", "action")
        return f"Confirm executing '{op}' on {target}?"
    return f"Confirm execution of '{skill_name}' on {target}?"

class ConfirmationGate:
    def __init__(self):
        # confirmation_id -> PendingConfirmation
        self._pending: dict[str, PendingConfirmation] = {}

    def create_confirmation(
        self,
        user_id: str,
        sender_device_id: str,
        intent: ResolvedIntent,
        remaining_plan: list[ResolvedIntent] | None = None,
        timeout: float = settings.CONFIRMATION_TIMEOUT_SECONDS
    ) -> PendingConfirmation:
        conf_id = f"conf-{uuid.uuid4().hex[:8]}"
        now = time.time()
        prompt = generate_prompt_for_intent(intent)

        record = PendingConfirmation(
            id=conf_id,
            user_id=user_id,
            sender_device_id=sender_device_id,
            intent=intent,
            remaining_plan=remaining_plan or [],
            created_at=now,
            expires_at=now + timeout,
            status="pending",
            prompt=prompt
        )
        self._pending[conf_id] = record
        return record

    def get(self, confirmation_id: str) -> PendingConfirmation | None:
        record = self._pending.get(confirmation_id)
        if not record:
            return None
        if record.status == "pending" and time.time() > record.expires_at:
            record.status = "expired"
        return record

    def confirm(self, confirmation_id: str, user_id: str) -> tuple[bool, PendingConfirmation | None, str]:
        record = self.get(confirmation_id)
        if not record:
            return False, None, "Confirmation request not found"
        if record.user_id != user_id:
            return False, None, "Unauthorized confirmation request"
        if record.status == "expired" or time.time() > record.expires_at:
            record.status = "expired"
            return False, record, "Confirmation request has expired"
        if record.status != "pending":
            return False, record, f"Confirmation request is already {record.status}"

        record.status = "confirmed"
        return True, record, "Confirmed"

    def cancel(self, confirmation_id: str, user_id: str) -> tuple[bool, PendingConfirmation | None, str]:
        record = self.get(confirmation_id)
        if not record:
            return False, None, "Confirmation request not found"
        if record.user_id != user_id:
            return False, None, "Unauthorized confirmation request"
        if record.status == "expired" or time.time() > record.expires_at:
            record.status = "expired"
            return False, record, "Confirmation request has expired"
        if record.status != "pending":
            return False, record, f"Confirmation request is already {record.status}"

        record.status = "cancelled"
        return True, record, "Cancelled"

confirmation_gate = ConfirmationGate()
