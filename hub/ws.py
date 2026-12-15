import asyncio
import logging

from fastapi import APIRouter, Query, WebSocket, WebSocketDisconnect, status

from hub.calls.relay import call_relay
from hub.clipboard.sync import clipboard_sync_manager
from hub.confirm import confirmation_gate
from hub.db import Device, SessionLocal, utcnow
from hub.dialog import dialog_manager
from hub.handover.manager import handover_manager
from hub.mirror.manager import screen_mirror_manager
from hub.notifications.relay import notification_relay
from hub.registry import registry
from hub.router import command_router
from hub.schemas import WSCommandMessage, WSResultMessage
from hub.transfer.store import transfer_store
from hub.voice.ws_voice import format_execution_reply
from hub.wake.arbiter import wake_arbiter
from hub.wake.models import WakeClaim

logger = logging.getLogger(__name__)

import json

from hub.config import settings
from hub.reliability.idempotency import idempotency_store
from hub.security.ratelimit import rate_limiter
from hub.security.tickets import ticket_manager

router = APIRouter(tags=["websocket"])

@router.websocket("/ws")
async def websocket_endpoint(
    websocket: WebSocket,
    ticket: str | None = Query(None),
    token: str | None = Query(None),
    protocol_version: str | None = Query(None)
):
    # Check protocol version
    if protocol_version and protocol_version not in settings.SUPPORTED_PROTOCOL_VERSIONS:
        await websocket.close(
            code=status.WS_1002_PROTOCOL_ERROR,
            reason="Protocol version not supported. Please update your OneBridge app."
        )
        return

    # Check authentication (tickets required; raw tokens in URL prohibited)
    device = None
    with SessionLocal() as db:
        if ticket:
            rec = ticket_manager.consume_ticket(ticket)
            if not rec:
                await websocket.close(code=status.WS_1008_POLICY_VIOLATION, reason="Invalid or expired ticket")
                return
            device = db.query(Device).filter(Device.id == rec.device_id).first()
            if not device or device.is_revoked:
                await websocket.close(code=status.WS_1008_POLICY_VIOLATION, reason="Device revoked")
                return
        elif token:
            logger.warning("Rejected WebSocket connection: raw tokens in URL query are prohibited.")
            await websocket.close(
                code=status.WS_1008_POLICY_VIOLATION,
                reason="Raw tokens in URL query are prohibited. Obtain a ticket via POST /auth/ticket."
            )
            return
        else:
            await websocket.close(code=status.WS_1008_POLICY_VIOLATION, reason="Missing authentication ticket")
            return

        device_id = device.id
        user_id = device.user_id
        device_name = device.name
        device_platform = device.platform
        capabilities = list(device.capabilities)

        device.last_seen = utcnow()
        db.commit()

    await websocket.accept()

    # Register in in-memory registry (this also broadcasts online devices to the user)
    online_device = await registry.register(
        device_id=device_id,
        user_id=user_id,
        name=device_name,
        platform=device_platform,
        capabilities=capabilities,
        websocket=websocket
    )

    logger.info(f"Device connected: {device_name} ({device_id}) platform={device_platform}")

    # Check pending ready transfers for this newly connected device
    pending_transfers = transfer_store.list_pending_for_device(
        user_id, device_id, platform=device_platform
    )
    for p_trf in pending_transfers:
        try:
            await websocket.send_json({
                "type": "file_ready",
                "transfer_id": p_trf.transfer_id,
                "name": p_trf.file_name,
                "size": p_trf.file_size,
                "sha256": p_trf.sha256,
                "mime": p_trf.mime,
                "from_device": p_trf.from_device_id
            })
        except Exception:
            pass

    # Send mirrored notifications snapshot on reconnect
    await notification_relay.send_snapshot_to_device(user_id, websocket)

    try:
        while True:
            raw_text = await websocket.receive_text()
            if len(raw_text) > settings.MAX_WS_MESSAGE_SIZE_BYTES:
                logger.warning(f"Oversized message ({len(raw_text)} bytes) from {device_id}")
                await websocket.send_json({"type": "error", "message": "Message exceeds maximum allowed size"})
                continue

            try:
                data = json.loads(raw_text)
            except Exception:
                logger.warning(f"Malformed JSON from {device_id}")
                await websocket.send_json({"type": "error", "message": "Malformed message"})
                continue

            if not isinstance(data, dict):
                continue

            # Rate limit check per device
            allowed, _, _ = rate_limiter.check(f"ws_dev_{device_id}", max_requests=settings.RATE_LIMIT_PER_MINUTE_DEVICE, window_seconds=60.0)
            if not allowed:
                await websocket.send_json({"type": "error", "message": "Rate limit exceeded"})
                continue

            handover_manager.set_active_device(user_id, device_id)

            msg_type = data.get("type")

            if msg_type == "heartbeat":
                await registry.update_heartbeat(device_id)

            elif msg_type == "command":
                try:
                    cmd = WSCommandMessage(**data)
                    await registry.update_heartbeat(device_id)

                    is_dup, prev_res = idempotency_store.check_or_set(cmd.id)
                    if is_dup:
                        logger.info(f"Duplicate command ID {cmd.id} ignored")
                        if prev_res:
                            await websocket.send_json(prev_res)
                        continue

                    # Store task reference to prevent garbage collection
                    asyncio_task = asyncio.create_task(  # noqa: F841
                        command_router.handle_command(online_device, cmd)
                    )
                except Exception as e:
                    logger.warning(f"Malformed command from {device_id}: {e}")
                    await websocket.send_json({"type": "error", "message": "Malformed command"})

            elif msg_type == "result":
                try:
                    result = WSResultMessage(**data)
                    await registry.update_heartbeat(device_id)
                    await command_router.handle_result(result)
                except Exception as e:
                    logger.warning(f"Malformed result from {device_id}: {e}")

            elif msg_type == "text_command":
                text = data.get("text", "")
                await registry.update_heartbeat(device_id)

                async def _run_text_command(text=text):
                    turn_result = await dialog_manager.process_user_text(
                        user_id=user_id,
                        text=text,
                        sender_platform=device_platform,
                        sender_device_id=device_id
                    )
                    if turn_result.type == "clarify":
                        await websocket.send_json({
                            "type": "clarify",
                            "question": turn_result.question,
                            "missing_slots": turn_result.missing_slots
                        })
                    elif turn_result.type == "ready":
                        intent = turn_result.intent
                        if intent.requires_confirmation:
                            conf = confirmation_gate.create_confirmation(
                                user_id=user_id,
                                sender_device_id=device_id,
                                intent=intent,
                                remaining_plan=turn_result.plan[1:]
                            )
                            await websocket.send_json({
                                "type": "confirm_request",
                                "confirmation_id": conf.id,
                                "confirmation_level": intent.confirmation_level,
                                "skill": intent.skill.name,
                                "target": intent.target_device,
                                "params": intent.params,
                                "prompt": conf.prompt
                            })
                        else:
                            exec_res = await command_router.execute_plan(
                                user_id=user_id,
                                sender_device_id=device_id,
                                plan=turn_result.plan or [intent],
                                goal=text,
                            )
                            if exec_res.get("status") == "confirm_required":
                                await websocket.send_json({
                                    "type": "confirm_request",
                                    "confirmation_id": exec_res.get("confirmation_id"),
                                    "confirmation_level": exec_res.get("confirmation_level"),
                                    "skill": exec_res.get("skill"),
                                    "target": exec_res.get("target"),
                                    "params": exec_res.get("params") or {},
                                    "prompt": exec_res.get("prompt"),
                                })
                            else:
                                reply_text = format_execution_reply(
                                    exec_res.get("skill") or intent.skill.name,
                                    intent.target_device,
                                    exec_res,
                                    confirmed=False,
                                )
                                await websocket.send_json({
                                    "type": "command_status",
                                    "status": exec_res.get("status"),
                                    "outcome": exec_res.get("outcome"),
                                    "error": exec_res.get("error"),
                                    "reply": reply_text,
                                    "data": exec_res,
                                })
                    elif turn_result.type == "error":
                        await websocket.send_json({
                            "type": "command_status",
                            "status": "error",
                            "error": turn_result.error
                        })
                    elif turn_result.type == "unknown":
                        await websocket.send_json({
                            "type": "command_status",
                            "status": "error",
                            "error": turn_result.message
                        })

                asyncio.create_task(_run_text_command())

            elif msg_type == "confirm":
                conf_id = data.get("confirmation_id")
                await registry.update_heartbeat(device_id)

                async def _run_confirm(conf_id=conf_id):
                    ok, record, msg = confirmation_gate.confirm(conf_id, user_id)
                    if ok and record:
                        plan = [record.intent] + record.remaining_plan
                        exec_res = await command_router.execute_plan(
                            user_id=user_id,
                            sender_device_id=device_id,
                            plan=plan,
                            confirmed_indices={0},
                        )
                        if exec_res.get("status") == "confirm_required":
                            await websocket.send_json({
                                "type": "confirm_request",
                                "confirmation_id": exec_res.get("confirmation_id"),
                                "confirmation_level": exec_res.get("confirmation_level"),
                                "skill": exec_res.get("skill"),
                                "target": exec_res.get("target"),
                                "params": exec_res.get("params") or {},
                                "prompt": exec_res.get("prompt"),
                            })
                        else:
                            reply_text = format_execution_reply(
                                exec_res.get("skill") or record.intent.skill.name,
                                record.intent.target_device,
                                exec_res,
                                confirmed=True,
                            )
                            await websocket.send_json({
                                "type": "command_status",
                                "status": exec_res.get("status"),
                                "outcome": exec_res.get("outcome"),
                                "error": exec_res.get("error"),
                                "reply": reply_text,
                                "data": exec_res,
                            })
                    else:
                        await websocket.send_json({
                            "type": "command_status",
                            "status": "error",
                            "outcome": "failed",
                            "error": msg,
                            "reply": msg,
                        })

                asyncio.create_task(_run_confirm())

            elif msg_type == "cancel":
                conf_id = data.get("confirmation_id")
                await registry.update_heartbeat(device_id)

                async def _run_cancel(conf_id=conf_id):
                    ok, record, msg = confirmation_gate.cancel(conf_id, user_id)  # noqa: RUF059
                    await websocket.send_json({
                        "type": "command_status",
                        "status": "cancelled" if ok else "error",
                        "error": None if ok else msg
                    })

            elif msg_type == "clipboard_update":
                await registry.update_heartbeat(device_id)
                text = data.get("text", "")
                c_hash = data.get("hash")
                origin = data.get("origin_device", device_id)
                ok, _err, push_msg = clipboard_sync_manager.update_clipboard(user_id, origin, text, c_hash)
                if ok and push_msg:
                    await clipboard_sync_manager.fan_out_clipboard(user_id, origin, push_msg)

            elif msg_type == "file_ack":
                await registry.update_heartbeat(device_id)
                t_id = data.get("transfer_id")
                if t_id:
                    rec = transfer_store.get_record(t_id)
                    if rec and rec.user_id == user_id:
                        rec.status = "delivered"
                        transfer_store.delete_transfer_data(t_id)

            elif msg_type == "handover_accept":
                await registry.update_heartbeat(device_id)
                ho_id = data.get("handover_id")
                if ho_id:
                    await handover_manager.accept_handover(ho_id, user_id, device_id)

            elif msg_type == "wake_claim":
                await registry.update_heartbeat(device_id)
                import uuid
                claim = WakeClaim(
                    claim_id=data.get("claim_id", str(uuid.uuid4())),
                    device_id=device_id,
                    user_id=user_id,
                    detector_score=float(data.get("detector_score", 0.0)),
                    signal_level=float(data.get("signal_level", 0.0)),
                    screen_on=bool(data.get("screen_on", False)),
                    in_use=bool(data.get("in_use", False)),
                    charging=bool(data.get("charging", False))
                )
                asyncio.create_task(wake_arbiter.submit_claim(claim))

            elif msg_type == "wake_failed":
                await registry.update_heartbeat(device_id)
                claim_id = data.get("claim_id", "")
                asyncio.create_task(wake_arbiter.handle_wake_failed(user_id=user_id, device_id=device_id, claim_id=claim_id))

            elif msg_type == "notification_posted":
                await registry.update_heartbeat(device_id)
                asyncio.create_task(notification_relay.handle_posted(user_id, device_id, data))

            elif msg_type == "notification_removed":
                await registry.update_heartbeat(device_id)
                notif_id = str(data.get("id") or data.get("notification_id") or "")
                asyncio.create_task(notification_relay.handle_removed(user_id, device_id, notif_id))

            elif msg_type == "notification_action_result":
                await registry.update_heartbeat(device_id)
                asyncio.create_task(notification_relay.handle_action_result(user_id, data))

            elif msg_type == "notification_action":
                await registry.update_heartbeat(device_id)
                notif_id = str(data.get("notification_id") or "")
                action = str(data.get("action") or "dismiss")
                reply_text = data.get("reply_text")
                asyncio.create_task(notification_relay.dispatch_action(user_id, notif_id, action, reply_text))

            elif msg_type == "call_state":
                await registry.update_heartbeat(device_id)
                asyncio.create_task(call_relay.handle_call_state(user_id, device_id, data))

            elif msg_type == "call_action":
                await registry.update_heartbeat(device_id)
                action = str(data.get("action") or "")
                call_id = data.get("call_id")
                asyncio.create_task(call_relay.dispatch_call_action(user_id, action, call_id))

            elif msg_type == "call_action_result":
                await registry.update_heartbeat(device_id)
                asyncio.create_task(call_relay.handle_call_action_result(user_id, data))

            elif msg_type == "device_telemetry":
                raw_tel = data.get("telemetry") if isinstance(data.get("telemetry"), dict) else data
                clean_tel: dict = {}
                pct = raw_tel.get("battery_pct")
                if isinstance(pct, (int, float)) and not isinstance(pct, bool):
                    clean_tel["battery_pct"] = max(0, min(100, int(pct)))
                if "charging" in raw_tel:
                    clean_tel["charging"] = bool(raw_tel.get("charging"))
                if "wifi_connected" in raw_tel:
                    clean_tel["wifi_connected"] = bool(raw_tel.get("wifi_connected"))
                await registry.update_telemetry(device_id, clean_tel, broadcast=True)

            elif msg_type == "screen_mirror_request":
                await registry.update_heartbeat(device_id)
                target_id = str(data.get("target_device_id") or "").strip()
                target_dev = await registry.resolve_target(
                    user_id=user_id,
                    sender_device_id=device_id,
                    target=target_id or ("windows" if device_platform == "android" else "android"),
                )
                if not target_dev or target_dev.user_id != user_id or target_dev.device_id == device_id:
                    await websocket.send_json({
                        "type": "screen_mirror_status",
                        "status": "offline",
                        "view_only": True,
                        "error": "Target device is offline",
                    })
                else:
                    if device_platform == "android":
                        source_dev = await registry.get_device(device_id)
                        viewer_dev = target_dev
                    else:
                        viewer_dev = await registry.get_device(device_id)
                        source_dev = target_dev
                    viewer_name = viewer_dev.name if viewer_dev else "Windows PC"
                    source_name = source_dev.name if source_dev else "Phone"
                    session, displaced = screen_mirror_manager.create_request(
                        user_id=user_id,
                        requester_device_id=device_id,
                        viewer_device_id=viewer_dev.device_id if viewer_dev else device_id,
                        source_device_id=source_dev.device_id if source_dev else target_dev.device_id,
                        viewer_name=viewer_name,
                        source_name=source_name,
                    )
                    for old_sess, peer_id in displaced:
                        peer_dev = await registry.get_device(peer_id)
                        if peer_dev and peer_dev.user_id == user_id:
                            try:
                                await peer_dev.websocket.send_json({
                                    "type": "screen_mirror_stop",
                                    "session_id": old_sess.session_id,
                                    "reason": "superseded",
                                    "view_only": True,
                                })
                            except Exception:
                                pass

                    if session.status == "active":
                        # Phone initiated after explicit local consent prompt
                        if viewer_dev:
                            await viewer_dev.websocket.send_json(
                                session.to_status_payload()
                            )
                        await websocket.send_json(session.to_status_payload())
                    else:
                        # Desktop requested: ask phone for per-session explicit consent
                        if source_dev:
                            await source_dev.websocket.send_json({
                                "type": "screen_mirror_request",
                                "session_id": session.session_id,
                                "viewer_device_id": session.viewer_device_id,
                                "viewer_name": session.viewer_name,
                                "view_only": True,
                            })
                        await websocket.send_json(session.to_status_payload())

            elif msg_type == "screen_mirror_response":
                await registry.update_heartbeat(device_id)
                session_id = str(data.get("session_id") or "")
                accepted = bool(data.get("accepted"))
                ok_resp, session_rec, err_msg = screen_mirror_manager.respond_consent(
                    session_id=session_id,
                    user_id=user_id,
                    responder_device_id=device_id,
                    accepted=accepted,
                )
                if not ok_resp or not session_rec:
                    await websocket.send_json({
                        "type": "screen_mirror_status",
                        "session_id": session_id,
                        "status": "rejected",
                        "view_only": True,
                        "error": err_msg,
                    })
                else:
                    status_payload = session_rec.to_status_payload()
                    await websocket.send_json(status_payload)
                    viewer_dev = await registry.get_device(session_rec.viewer_device_id)
                    if viewer_dev and viewer_dev.user_id == user_id:
                        await viewer_dev.websocket.send_json(status_payload)

            elif msg_type in ("screen_mirror_offer", "screen_mirror_answer", "screen_mirror_ice"):
                await registry.update_heartbeat(device_id)
                session_id = str(data.get("session_id") or "")
                kind_map = {
                    "screen_mirror_offer": "offer",
                    "screen_mirror_answer": "answer",
                    "screen_mirror_ice": "ice",
                }
                ok_sig, _rec, peer_id, sig_err = screen_mirror_manager.validate_signal(
                    session_id=session_id,
                    user_id=user_id,
                    sender_device_id=device_id,
                    signal_kind=kind_map[msg_type],  # type: ignore[arg-type]
                )
                if not ok_sig or not peer_id:
                    await websocket.send_json({
                        "type": "screen_mirror_status",
                        "session_id": session_id,
                        "status": "rejected",
                        "view_only": True,
                        "error": sig_err,
                    })
                else:
                    peer_dev = await registry.get_device(peer_id)
                    if peer_dev and peer_dev.user_id == user_id:
                        if msg_type == "screen_mirror_ice":
                            relay_payload = {
                                "type": "screen_mirror_ice",
                                "session_id": session_id,
                                "candidate": str(data.get("candidate") or ""),
                                "sdpMid": data.get("sdpMid"),
                                "sdpMLineIndex": data.get("sdpMLineIndex"),
                                "view_only": True,
                            }
                        else:
                            relay_payload = {
                                "type": msg_type,
                                "session_id": session_id,
                                "sdp": str(data.get("sdp") or ""),
                                "view_only": True,
                            }
                        await peer_dev.websocket.send_json(relay_payload)

            elif msg_type == "screen_mirror_stop":
                await registry.update_heartbeat(device_id)
                session_id = str(data.get("session_id") or "")
                reason = str(data.get("reason") or "stopped")
                rec, peer_id = screen_mirror_manager.stop_session(
                    session_id=session_id,
                    user_id=user_id,
                    actor_device_id=device_id,
                    reason=reason,
                )
                if rec:
                    stop_payload = {
                        "type": "screen_mirror_stop",
                        "session_id": rec.session_id,
                        "reason": reason,
                        "view_only": True,
                    }
                    await websocket.send_json(stop_payload)
                    if peer_id:
                        peer_dev = await registry.get_device(peer_id)
                        if peer_dev and peer_dev.user_id == user_id:
                            await peer_dev.websocket.send_json(stop_payload)

            elif msg_type in ("screen_mirror_input", "remote_input", "remote_tap", "remote_swipe"):
                await websocket.send_json({
                    "type": "screen_mirror_status",
                    "session_id": str(data.get("session_id") or ""),
                    "status": "rejected",
                    "view_only": True,
                    "error": "view_only_enforced",
                })

            else:
                logger.debug(f"Unknown message type '{msg_type}' from {device_id}")


    except WebSocketDisconnect:
        logger.info(f"Device disconnected: {device_id}")
    except Exception as e:
        logger.info(f"WebSocket connection ended for {device_id}: {e}")
    finally:
        revoked_mirrors = screen_mirror_manager.revoke_device_sessions(
            user_id=user_id,
            device_id=device_id,
            reason="disconnected",
        )
        for sess, peer_id in revoked_mirrors:
            peer_dev = await registry.get_device(peer_id)
            if peer_dev and peer_dev.user_id == user_id:
                try:
                    await peer_dev.websocket.send_json({
                        "type": "screen_mirror_stop",
                        "session_id": sess.session_id,
                        "reason": "peer_disconnected",
                        "view_only": True,
                    })
                except Exception:
                    pass
        await registry.unregister(device_id)
        try:
            with SessionLocal() as db:
                db_device = db.get(Device, device_id)
                if db_device:
                    db_device.last_seen = utcnow()
                    db.commit()
        except Exception:
            pass
