import logging
import time
from typing import Any

from fastapi import APIRouter, Depends, HTTPException, status

from hub.auth import get_current_device
from hub.db import Device
from hub.notifications.filters import DEFAULT_SUGGESTED_ALLOWLIST, notification_filter
from hub.notifications.models import (
    NotificationActionRequest,
    NotificationAllowlistPayload,
    NotificationItem,
)
from hub.notifications.store import notification_store
from hub.registry import registry
from hub.reliability.health import metrics_collector

logger = logging.getLogger(__name__)

router = APIRouter(prefix="/notifications", tags=["notifications"])


class NotificationRelay:
    async def handle_posted(self, user_id: str, source_device_id: str, payload: dict[str, Any]) -> bool:
        package_name = str(payload.get("package_name") or "").strip()
        title = str(payload.get("title") or "")
        body = str(payload.get("body") or payload.get("text") or "")
        notif_id = str(payload.get("id") or "").strip()

        if not notif_id or not package_name:
            metrics_collector.record_notification_filtered("invalid")
            return False

        allowed, reason = notification_filter.should_mirror(
            user_id=user_id,
            package_name=package_name,
            title=title,
            body=body,
        )
        if not allowed:
            metrics_collector.record_notification_filtered(reason)
            logger.debug("Filtered notification pkg=%s reason=%s", package_name, reason)
            return False

        item = NotificationItem(
            id=notif_id,
            user_id=user_id,
            device_id=source_device_id,
            package_name=package_name,
            app_name=str(payload.get("app_name") or package_name),
            title=title,
            body=body,
            timestamp=float(payload.get("timestamp") or time.time()),
            can_reply=bool(payload.get("can_reply", False)),
            actions=list(payload.get("actions") or []),
            dismissed=False,
            category=str(payload.get("category") or "general"),
        )
        notification_store.add(user_id, item)
        metrics_collector.record_notification_relayed()

        await self._broadcast_to_other_devices(
            user_id=user_id,
            exclude_device_id=source_device_id,
            message={"type": "notification_mirror", "notification": item.model_dump()},
        )
        return True

    async def handle_removed(self, user_id: str, source_device_id: str, notif_id: str) -> None:
        if not notif_id:
            return
        notification_store.dismiss(user_id, notif_id)
        await self._broadcast_to_other_devices(
            user_id=user_id,
            exclude_device_id=source_device_id,
            message={"type": "notification_dismissed", "notification_id": notif_id},
        )

    async def send_snapshot_to_device(self, user_id: str, websocket: Any) -> None:
        items = notification_store.list_for_user(user_id, include_dismissed=False, limit=50)
        if not items:
            return
        try:
            await websocket.send_json({
                "type": "notification_snapshot",
                "notifications": [item.model_dump() for item in items],
            })
        except Exception as e:
            logger.warning("Failed sending notification snapshot: %s", e)

    async def dispatch_action(
        self,
        user_id: str,
        notif_id: str,
        action: str,
        reply_text: str | None = None,
    ) -> dict[str, Any]:
        item = notification_store.get(user_id, notif_id)
        if not item or item.dismissed:
            metrics_collector.record_notification_action("expired")
            return {"status": "error", "error": "NOTIFICATION_EXPIRED"}

        if action == "reply" and not item.can_reply:
            metrics_collector.record_notification_action("unsupported")
            return {"status": "error", "error": "REPLY_UNSUPPORTED"}

        android_dev = await registry.resolve_target(user_id=user_id, sender_device_id="", target="android")
        if not android_dev:
            metrics_collector.record_notification_action("error")
            return {"status": "offline", "error": "Phone offline"}

        try:
            await android_dev.websocket.send_json({
                "type": "notification_action",
                "notification_id": notif_id,
                "package_name": item.package_name,
                "action": action,
                "reply_text": reply_text,
            })
            if action == "dismiss":
                notification_store.dismiss(user_id, notif_id)
            metrics_collector.record_notification_action("ok")
            return {"status": "ok", "notification_id": notif_id, "action": action}
        except Exception as e:
            metrics_collector.record_notification_action("error")
            logger.warning("Failed dispatching notification action: %s", e)
            return {"status": "error", "error": "Dispatch failed"}

    async def handle_action_result(self, user_id: str, payload: dict[str, Any]) -> None:
        notif_id = str(payload.get("notification_id") or "")
        result_status = str(payload.get("status") or "ok")
        error_code = payload.get("error")

        if result_status == "expired" or error_code == "NOTIFICATION_EXPIRED":
            notification_store.dismiss(user_id, notif_id)
            metrics_collector.record_notification_action("expired")
        elif result_status == "ok":
            metrics_collector.record_notification_action("ok")
        else:
            metrics_collector.record_notification_action("error")

        await self._broadcast_to_other_devices(
            user_id=user_id,
            exclude_device_id="",
            message={
                "type": "notification_action_status",
                "notification_id": notif_id,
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
                logger.debug("Failed notification broadcast to %s: %s", dev.device_id, e)


notification_relay = NotificationRelay()


@router.get("")
async def list_notifications(
    limit: int = 50,
    current_device: Device = Depends(get_current_device),
) -> dict[str, Any]:
    items = notification_store.list_for_user(current_device.user_id, include_dismissed=False, limit=limit)
    return {
        "notifications": [i.model_dump() for i in items],
        "count": len(items),
    }


@router.get("/allowlist")
async def get_allowlist(
    current_device: Device = Depends(get_current_device),
) -> dict[str, Any]:
    return {
        "packages": notification_filter.get_allowlist(current_device.user_id),
        "suggested": DEFAULT_SUGGESTED_ALLOWLIST,
    }


@router.put("/allowlist")
async def update_allowlist(
    payload: NotificationAllowlistPayload,
    current_device: Device = Depends(get_current_device),
) -> dict[str, Any]:
    updated = notification_filter.set_allowlist(current_device.user_id, payload.packages)
    return {"status": "ok", "packages": updated}


@router.post("/{notif_id}/action")
async def act_on_notification(
    notif_id: str,
    payload: NotificationActionRequest,
    current_device: Device = Depends(get_current_device),
) -> dict[str, Any]:
    if payload.action == "reply" and not (payload.reply_text and payload.reply_text.strip()):
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="reply_text is required for reply action",
        )
    res = await notification_relay.dispatch_action(
        user_id=current_device.user_id,
        notif_id=notif_id,
        action=payload.action,
        reply_text=payload.reply_text,
    )
    if res.get("status") != "ok":
        raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail=res.get("error", "Action failed"))
    return res


@router.delete("")
async def clear_all_notifications(
    current_device: Device = Depends(get_current_device),
) -> dict[str, Any]:
    cleared = notification_store.clear_user(current_device.user_id)
    android_dev = await registry.resolve_target(user_id=current_device.user_id, sender_device_id="", target="android")
    if android_dev:
        try:
            await android_dev.websocket.send_json({"type": "notification_clear_all"})
        except Exception:
            pass
    return {"status": "ok", "cleared": cleared}
