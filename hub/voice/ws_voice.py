import json
import logging

from fastapi import APIRouter, Query, WebSocket, WebSocketDisconnect, status

from hub.config import settings
from hub.confirm import confirmation_gate
from hub.db import Device, SessionLocal
from hub.dialog import dialog_manager
from hub.personalization.store import preference_store
from hub.router import command_router
from hub.voice.session import (
    classify_spoken_confirmation,
    is_stt_hallucination,
    strip_wake_phrase,
    voice_session_manager,
)
from hub.voice.stt import normalize_language_hint, stt_orchestrator
from hub.voice.tts import tts_orchestrator

logger = logging.getLogger(__name__)

from hub.security.tickets import ticket_manager

router = APIRouter(tags=["voice"])

_PANEL_LABELS = {
    "wifi": "Wi-Fi",
    "bluetooth": "Bluetooth",
    "data": "Mobile Data",
    "mobile_data": "Mobile Data",
    "hotspot": "Hotspot",
    "airplane_mode": "Airplane Mode",
    "battery_saver": "Battery Saver",
    "brightness": "Display",
    "auto_rotate": "Auto-rotate",
}


def format_execution_reply(skill_name: str, target_device: str, exec_res: dict, confirmed: bool = False) -> str:
    steps = exec_res.get("completed_steps") or []
    last_res = (steps[-1].get("result", {}) or {}) if steps else exec_res
    last_data = last_res.get("data", {}) if isinstance(last_res, dict) else {}
    if not isinstance(last_data, dict):
        last_data = {}

    outcome = (
        last_res.get("outcome")
        or last_data.get("status")
        or exec_res.get("outcome")
        or ("failed" if exec_res.get("status") != "ok" else "done")
    )
    err = last_res.get("error") or exec_res.get("error")
    missing = last_data.get("missing") or last_data.get("permission") or err

    if outcome == "permission_missing":
        what = str(missing).strip() if missing else "required permission"
        return f"Missing {what} permission."

    if outcome == "unsupported":
        what = str(missing).strip() if missing and str(missing).lower() != "unsupported" else skill_name
        if "whatsapp" in what.lower() or (skill_name == "send_whatsapp" and last_data.get("whatsapp_installed") is False):
            return "WhatsApp is not installed."
        return f"{skill_name} unsupported ({what})."

    if outcome == "failed" or exec_res.get("status") != "ok":
        if err and "whatsapp" in str(err).lower() and "not installed" in str(err).lower():
            return "WhatsApp is not installed."
        return str(err).rstrip(".") + "." if err else "Command failed."

    if last_data.get("dialer_only") or last_data.get("action_mode") == "open_dialer_only":
        return "Opened the dialer. Tap call to confirm."

    if last_data.get("opened_whatsapp"):
        return "Message is ready, tap send."

    if last_data.get("sms_dispatched"):
        return "SMS sent."

    if last_data.get("status_text") == "opened panel" or (
        skill_name == "quick_settings" and outcome == "opened_ui"
    ):
        raw_setting = str(last_data.get("setting", "settings")).lower()
        label = _PANEL_LABELS.get(raw_setting, raw_setting.replace("_", " ").title())
        return f"Opened the {label} panel, tap to switch."

    if skill_name == "pc_file_and_system" and last_data.get("opened_file"):
        return f"Opened {last_data['opened_file']}."

    if skill_name == "pc_file_and_system" and last_data.get("opened"):
        return "Opened folder."

    if skill_name == "open_website" or last_data.get("opened_website"):
        host = str(last_data.get("host") or "website").strip()
        return f"Opened {host}."

    if skill_name == "web_search" or (last_data.get("url") and last_data.get("query")):
        engine = str(last_data.get("engine") or "web").title()
        return f"Searching {engine} for {last_data['query']}."

    if outcome == "opened_ui":
        return "Opened. Tap to finish."

    if skill_name == "read_notifications" and last_data.get("summary"):
        return str(last_data["summary"])

    if skill_name == "quick_settings" and str(last_data.get("setting", "")).lower() == "brightness":
        return "Brightness updated."

    if last_data.get("summary"):
        return str(last_data["summary"])

    if last_data.get("opened_app") or last_data.get("launched"):
        app_label = str(last_data.get("app_name") or last_data.get("launched") or "").strip()
        return f"Opening {app_label}." if app_label else "Opened."

    if skill_name == "get_battery" or "battery_pct" in last_data:
        pct = last_data.get("battery_pct")
        if pct is None:
            return "Phone battery is unavailable."
        charging_note = " and charging" if last_data.get("charging") else ""
        wifi_note = " on Wi-Fi" if last_data.get("wifi_connected") is True else ""
        return f"Phone battery is {pct}%{charging_note}{wifi_note}."

    if skill_name == "find_file" and isinstance(last_data.get("matches"), list):
        matches = last_data["matches"]
        if not matches:
            return "No matching files found."
        first_name = str((matches[0] or {}).get("name") or "").strip() if isinstance(matches[0], dict) else ""
        if len(matches) == 1:
            return f"Found {first_name}." if first_name else "Found 1 file."
        return f"Found {len(matches)} matches, top result {first_name}." if first_name else f"Found {len(matches)} matches."

    if skill_name == "pc_file_and_system":
        pc_op = str(last_data.get("operation") or "").lower()
        pc_replies = {
            "show_desktop": "Showing desktop.",
            "minimize_window": "Window minimized.",
            "maximize_window": "Window maximized.",
            "snap_left": "Snapped window left.",
            "snap_right": "Snapped window right.",
            "sleep_display": "Display turned off.",
        }
        if pc_op in pc_replies:
            return pc_replies[pc_op]

    if "volume" in last_data:
        return f"Done. Volume {last_data['volume']}%."

    if last_data.get("locked") is True:
        return f"Locked {target_device}."

    return "Done."


def format_stt_error_message(exc: Exception) -> str:
    """Return a clean, user-facing STT failure message without leaking internals."""
    detail = str(exc or "").lower()
    if "not installed" in detail or "not configured" in detail:
        return (
            "Speech recognition is unavailable. Install faster-whisper locally "
            "or set ONEBRIDGE_GEMINI_API_KEY."
        )
    if isinstance(exc, LookupError) or "404" in detail or "model unavailable" in detail:
        return "Speech recognition model unavailable. Check ONEBRIDGE_GEMINI_STT_MODEL."
    if "circuit breaker" in detail or "temporarily unavailable" in detail:
        return "Speech recognition is temporarily unavailable. Please try again shortly."
    if isinstance(exc, TimeoutError) or "timed out" in detail or "timeout" in detail:
        return "Speech recognition timed out. Please try again."
    if isinstance(exc, PermissionError) or "auth error" in detail or "401" in detail or "403" in detail:
        return "Speech recognition authentication failed. Check ONEBRIDGE_GEMINI_API_KEY."
    if "rate limit" in detail or "429" in detail:
        return "Speech recognition is busy. Please try again in a moment."
    if isinstance(exc, ConnectionError) or "network" in detail:
        return "Could not reach speech recognition service. Check your connection."
    return "Speech recognition failed. Please try again."


@router.websocket("/voice")
async def voice_websocket_endpoint(
    websocket: WebSocket,
    ticket: str | None = Query(None),
    token: str | None = Query(None),
    protocol_version: str | None = Query(None)
):
    if protocol_version and protocol_version not in settings.SUPPORTED_PROTOCOL_VERSIONS:
        await websocket.close(
            code=status.WS_1002_PROTOCOL_ERROR,
            reason="Protocol version not supported. Please update your OneBridge app."
        )
        return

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
            logger.warning("Rejected voice WebSocket connection: raw tokens in URL query are prohibited.")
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
        device_platform = device.platform
        device_name = device.name

    await websocket.accept()
    logger.info(f"Voice WebSocket connected for {device_name} ({device_id})")

    session = voice_session_manager.get_or_create(user_id=user_id, device_id=device_id)
    tts_mode = settings.DEFAULT_TTS_PROVIDER

    async def send_spoken_reply(
        reply_text: str,
        expect_reply: bool = False,
        action: str = "none"
    ):
        # Send reply JSON
        await websocket.send_json({
            "type": "reply",
            "text": reply_text,
            "speak": True,
            "tts": tts_mode,
            "expect_reply": expect_reply,
            "action": action
        })

        # If hub TTS requested, synthesize audio and stream chunks
        if tts_mode == "hub":
            try:
                audio_bytes = await tts_orchestrator.synthesize(reply_text)
                # Stream in 1024-byte chunks
                chunk_size = 1024
                for i in range(0, len(audio_bytes), chunk_size):
                    chunk = audio_bytes[i:i + chunk_size]
                    await websocket.send_bytes(chunk)
            except Exception as e:
                logger.error(f"TTS synthesis failed: {e}")

        if not expect_reply:
            session.state = "idle"
            await websocket.send_json({"type": "done"})

    async def handle_complete_utterance():
        session.state = "thinking"
        had_speech = session.vad.has_speech
        audio_bytes = session.get_audio_bytes()
        avg_energy = session.vad._calculate_energy(audio_bytes) if len(audio_bytes) >= 1600 else 0.0
        # Reset VAD immediately so trailing frames cannot re-trigger STT on old audio
        session.vad.reset()
        await websocket.send_json({"type": "thinking"})

        if len(audio_bytes) < 1600 or (not had_speech and avg_energy < 0.005):
            session.state = "idle"
            await websocket.send_json({
                "type": "error",
                "code": "no_speech",
                "message": "No audio detected. Check your microphone.",
            })
            return

        try:
            raw_transcript = await stt_orchestrator.transcribe_with_fallback(
                pcm_bytes=audio_bytes,
                sample_rate=settings.SAMPLE_RATE,
                language=session.language,
            )
        except Exception as e:
            logger.error("STT failed (%s)", type(e).__name__)
            session.state = "idle"
            await websocket.send_json({
                "type": "error",
                "code": "stt_failed",
                "message": format_stt_error_message(e),
            })
            return

        await websocket.send_json({
            "type": "final_transcript",
            "text": raw_transcript
        })

        text = strip_wake_phrase(raw_transcript)
        if not text or (
            not session.waiting_for_confirmation
            and not session.waiting_for_clarification
            and is_stt_hallucination(text)
        ):
            session.state = "idle"
            await websocket.send_json({"type": "done"})
            return

        # Check if session is expecting a spoken confirmation or clarification
        if session.waiting_for_confirmation and session.pending_confirmation_id:
            choice = classify_spoken_confirmation(text)
            if choice is True:
                ok, record, msg = confirmation_gate.confirm(session.pending_confirmation_id, user_id)
                if ok and record:
                    plan = [record.intent] + record.remaining_plan
                    exec_res = await command_router.execute_plan(
                        user_id=user_id,
                        sender_device_id=device_id,
                        plan=plan,
                        confirmed_indices={0},
                    )
                    if exec_res.get("status") == "confirm_required":
                        session.set_pending_confirmation(str(exec_res.get("confirmation_id") or ""))
                        await send_spoken_reply(
                            reply_text=str(exec_res.get("prompt") or "Confirm?"),
                            expect_reply=True,
                            action="confirm",
                        )
                        session.start_listening()
                        await websocket.send_json({"type": "listening"})
                        return
                    reply_msg = format_execution_reply(
                        record.intent.skill.name,
                        record.intent.target_device,
                        exec_res,
                        confirmed=True,
                    )
                else:
                    reply_msg = f"{msg}."
                session.clear_pending()
                await send_spoken_reply(reply_msg, expect_reply=False)
                return

            elif choice is False:
                confirmation_gate.cancel(session.pending_confirmation_id, user_id)
                session.clear_pending()
                await send_spoken_reply("Cancelled.", expect_reply=False)
                return

            else:
                # Unclear response
                session.reprompt_count += 1
                if session.reprompt_count == 1:
                    reprompt_msg = "Say yes or no."
                    await send_spoken_reply(reprompt_msg, expect_reply=True, action="confirm")
                    session.start_listening()
                    await websocket.send_json({"type": "listening"})
                    return
                else:
                    confirmation_gate.cancel(session.pending_confirmation_id, user_id)
                    session.clear_pending()
                    await send_spoken_reply("Cancelled.", expect_reply=False)
                    return

        # Route through Phase 2 dialog & intent pipeline
        turn_result = await dialog_manager.process_user_text(
            user_id=user_id,
            text=text,
            sender_platform=device_platform,
            sender_device_id=device_id
        )

        if turn_result.type == "clarify":
            session.set_pending_clarification()
            await send_spoken_reply(
                reply_text=turn_result.question,
                expect_reply=True,
                action="clarify"
            )
            session.start_listening()
            await websocket.send_json({"type": "listening"})
            return

        elif turn_result.type == "ready":
            intent = turn_result.intent
            if intent.requires_confirmation:
                conf = confirmation_gate.create_confirmation(
                    user_id=user_id,
                    sender_device_id=device_id,
                    intent=intent,
                    remaining_plan=turn_result.plan[1:]
                )
                session.set_pending_confirmation(conf.id)
                await send_spoken_reply(
                    reply_text=conf.prompt,
                    expect_reply=True,
                    action="confirm"
                )
                session.start_listening()
                await websocket.send_json({"type": "listening"})
                return
            else:
                exec_res = await command_router.execute_plan(
                    user_id=user_id,
                    sender_device_id=device_id,
                    plan=turn_result.plan or [intent],
                    goal=text,
                )
                if exec_res.get("status") == "confirm_required":
                    session.set_pending_confirmation(str(exec_res.get("confirmation_id") or ""))
                    await send_spoken_reply(
                        reply_text=str(exec_res.get("prompt") or "Confirm?"),
                        expect_reply=True,
                        action="confirm",
                    )
                    session.start_listening()
                    await websocket.send_json({"type": "listening"})
                    return
                reply_msg = format_execution_reply(
                    intent.skill.name,
                    intent.target_device,
                    exec_res,
                    confirmed=False,
                )
                await send_spoken_reply(reply_msg, expect_reply=False)
                return

        elif turn_result.type == "error":
            await send_spoken_reply(str(turn_result.error or "Failed."), expect_reply=False)
            return

        else:
            await send_spoken_reply("Didn't catch that.", expect_reply=False)
            return

    try:
        while True:
            message = await websocket.receive()
            if "text" in message:
                try:
                    data = json.loads(message["text"])
                except Exception:
                    continue

                msg_type = data.get("type")

                if msg_type == "voice_start":
                    mode = data.get("mode", "push_to_talk")
                    tts_mode = data.get("tts", settings.DEFAULT_TTS_PROVIDER)
                    raw_lang = data.get("language")
                    if raw_lang is not None and str(raw_lang).strip():
                        session.language = normalize_language_hint(str(raw_lang))
                    else:
                        saved_lang = preference_store.get_preference(
                            user_id, "speech_language", default=settings.STT_LANGUAGE
                        )
                        session.language = normalize_language_hint(str(saved_lang or settings.STT_LANGUAGE))
                    session.mode = mode
                    session.start_listening()
                    await websocket.send_json({"type": "listening", "language": session.language})

                elif msg_type == "set_language":
                    session.language = normalize_language_hint(data.get("language"))
                    await websocket.send_json({"type": "language_updated", "language": session.language})

                elif msg_type == "voice_end":
                    if session.state == "listening":
                        await handle_complete_utterance()

                elif msg_type == "voice_cancel":
                    session.clear_pending()
                    session.state = "idle"
                    await websocket.send_json({"type": "done"})

            elif "bytes" in message:
                pcm_frame = message["bytes"]
                if session.state == "listening":
                    vad_status, _ = session.add_audio_frame(pcm_frame)

                    if vad_status == "no_speech":
                        session.vad.reset()
                        await websocket.send_json({
                            "type": "error",
                            "code": "no_speech",
                            "message": "No speech detected"
                        })
                        session.state = "idle"

                    elif vad_status in ("endpoint_detected", "hard_cap"):
                        await handle_complete_utterance()

    except WebSocketDisconnect:
        logger.info(f"Voice WebSocket disconnected: {device_id}")
    except Exception as e:
        logger.info(f"Voice WebSocket connection closed for {device_id}: {e}")
    finally:
        voice_session_manager.remove(user_id, device_id)
