import logging
import time
from dataclasses import dataclass, field
from typing import Any

from fastapi import APIRouter, Depends, HTTPException, status

from hub.auth import get_current_device
from hub.db import Device
from hub.personalization.store import preference_store
from hub.registry import registry
from hub.reliability.health import metrics_collector
from hub.skills.sms import format_last4

logger = logging.getLogger(__name__)

router = APIRouter(prefix="/calls", tags=["calls"])


@dataclass
class CallStateRecord:
    call_id: str
    user_id: str
    device_id: str
    state: str  # "ringing", "active", "ended"
    caller_display: str
    last4: str
    direction: str = "incoming"  # "incoming" or "outgoing"
    updated_at: float = field(default_factory=time.time)


class CallRelay:
    """
    Relays real-time incoming/active/ended phone call states to paired desktop devices
    and routes TelecomManager accept/reject commands back to Android.
    """

    def __init__(self):
        # user_id -> CallStateRecord
        self._active_calls: dict[str, CallStateRecord] = {}

    def resolve_caller_display(
        self,
        user_id: str,
        contact_name: str | None,
        phone_number: str | None,
    ) -> tuple[str, str]:
        """
        Caller resolution hierarchy:
        1. Phone-resolved contact name (never sending raw full number to logs)
        2. Personalization contact nickname / preference
        3. Masked last-4 digits fallback
        """
        last4 = format_last4(phone_number or "")
        name = (contact_name or "").strip()
        if not name and phone_number:
            try:
                nick = preference_store.get_contact_nickname(user_id, phone_number)
                if nick:
                    name = nick
            except Exception:
                pass
        if name:
            return f"{name} ••••• {last4}" if last4 != "unknown" else name, last4
        return f"Caller ••••• {last4}", last4

    async def handle_call_state(self, user_id: str, source_device_id: str, payload: dict[str, Any]) -> CallStateRecord:
        call_id = str(payload.get("call_id") or f"call-{int(time.time() * 1000)}")
        state = str(payload.get("state") or "ended").lower()
        if state not in ("ringing", "active", "ended"):
            state = "ended"

        existing = self._active_calls.get(user_id)
        raw_direction = str(payload.get("direction") or "").strip().lower()
        if raw_direction in ("incoming", "outgoing"):
            direction = raw_direction
        elif existing and existing.call_id == call_id and existing.direction in ("incoming", "outgoing"):
            direction = existing.direction
        elif state == "active":
            direction = "outgoing"
        else:
            direction = "incoming"

        contact_name = payload.get("contact_name")
        phone_number = payload.get("phone_number") or payload.get("number")
        caller_display, last4 = self.resolve_caller_display(user_id, contact_name, phone_number)

        record = CallStateRecord(
            call_id=call_id,
            user_id=user_id,
            device_id=source_device_id,
            state=state,
            caller_display=caller_display,
            last4=last4,
            direction=direction,
        )

        if state == "ended":
            self._active_calls.pop(user_id, None)
        else:
            self._active_calls[user_id] = record

        logger.info("Call state updated user=%s state=%s direction=%s last4=%s", user_id, state, direction, last4)

        await self._broadcast_to_other_devices(
            user_id=user_id,
            exclude_device_id=source_device_id,
            message={
                "type": "call_state",
                "call_id": call_id,
                "state": state,
                "direction": direction,
                "caller_display": caller_display,
                "last4": last4,
                "timestamp": record.updated_at,
            },
        )
        return record

    def get_active_call(self, user_id: str) -> CallStateRecord | None:
        return self._active_calls.get(user_id)

    async def dispatch_call_action(self, user_id: str, action: str, call_id: str | None = None) -> dict[str, Any]:
        if action not in ("answer", "reject", "end"):
            metrics_collector.record_call_action("error")
            return {"status": "error", "error": "INVALID_CALL_ACTION"}

        active = self._active_calls.get(user_id)
        if not active or (call_id and active.call_id != call_id) or active.state == "ended":
            metrics_collector.record_call_action("ended")
            return {"status": "error", "error": "CALL_ENDED"}

        android_dev = await registry.resolve_target(user_id=user_id, sender_device_id="", target="android")
        if not android_dev:
            metrics_collector.record_call_action("error")
            return {"status": "offline", "error": "Phone offline"}

        ws_action = "answer_call" if action == "answer" else "reject_call"
        try:
            await android_dev.websocket.send_json({
                "type": "call_action",
                "call_id": active.call_id,
                "action": ws_action,
            })
            metrics_collector.record_call_action("ok")
            return {"status": "ok", "call_id": active.call_id, "action": ws_action}
        except Exception as e:
            metrics_collector.record_call_action("error")
            logger.warning("Failed dispatching call action: %s", e)
            return {"status": "error", "error": "Dispatch failed"}

    async def handle_call_action_result(self, user_id: str, payload: dict[str, Any]) -> None:
        result_status = str(payload.get("status") or "ok")
        error_code = payload.get("error")
        call_id = str(payload.get("call_id") or "")

        if error_code == "CALL_ENDED" or result_status == "ended":
            self._active_calls.pop(user_id, None)
            metrics_collector.record_call_action("ended")
        elif result_status == "ok":
            metrics_collector.record_call_action("ok")
        else:
            metrics_collector.record_call_action("error")

        await self._broadcast_to_other_devices(
            user_id=user_id,
            exclude_device_id="",
            message={
                "type": "call_action_status",
                "call_id": call_id,
                "status": result_status,
                "error": error_code,
            },
        )

    async def _broadcast_to_other_devices(
        self,
        user_id: str,
        exclude_device_id: str,
        message: dict[str, Any],
    ) -> None:
        devices = await registry.get_user_devices(user_id)
        for dev in devices:
            if dev.device_id == exclude_device_id:
                continue
            try:
                await dev.websocket.send_json(message)
            except Exception as e:
                logger.debug("Failed call broadcast to %s: %s", dev.device_id, e)


call_relay = CallRelay()


@router.get("/active")
async def get_active_call_endpoint(
    current_device: Device = Depends(get_current_device),
) -> dict[str, Any]:
    active = call_relay.get_active_call(current_device.user_id)
    if not active:
        return {"active": False, "call": None}
    return {
        "active": True,
        "call": {
            "call_id": active.call_id,
            "state": active.state,
            "direction": active.direction,
            "caller_display": active.caller_display,
            "last4": active.last4,
            "updated_at": active.updated_at,
        },
    }


@router.post("/{action}")
async def call_action_endpoint(
    action: str,
    call_id: str | None = None,
    current_device: Device = Depends(get_current_device),
) -> dict[str, Any]:
    res = await call_relay.dispatch_call_action(current_device.user_id, action=action, call_id=call_id)
    if res.get("status") != "ok":
        raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail=res.get("error", "Call action failed"))
    return res
