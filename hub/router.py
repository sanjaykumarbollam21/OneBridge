import asyncio
import logging
import uuid
from typing import Any

from hub.config import settings
from hub.registry import OnlineDevice, registry
from hub.schemas import WSCommandMessage, WSResultMessage

logger = logging.getLogger(__name__)

VALID_OUTCOMES = {"done", "opened_ui", "unsupported", "permission_missing", "failed"}


def _resolve_outcome(result: WSResultMessage) -> str:
    data_status = str((result.data or {}).get("status") or "").lower()
    if result.outcome in VALID_OUTCOMES:
        return result.outcome
    if data_status in VALID_OUTCOMES:
        return data_status
    if result.status in VALID_OUTCOMES:
        return result.status
    if result.status == "ok":
        return "done"
    return "failed"

class CommandRouter:
    def __init__(self):
        # command_id -> asyncio.Future[WSResultMessage]
        self._pending_commands: dict[str, asyncio.Future] = {}
        self._lock = asyncio.Lock()

    async def handle_command(
        self,
        sender: OnlineDevice,
        command: WSCommandMessage,
        timeout: float = settings.COMMAND_TIMEOUT_SECONDS
    ):
        # 1. Resolve target
        target_device = await registry.resolve_target(
            user_id=sender.user_id,
            sender_device_id=sender.device_id,
            target=command.target
        )

        # 2. Check offline
        if not target_device:
            status_msg = {
                "type": "command_status",
                "command_id": command.id,
                "status": "offline"
            }
            try:
                await sender.websocket.send_json(status_msg)
            except Exception as e:
                logger.warning(f"Failed to send offline status to {sender.device_id}: {e}")
            return

        # 3. Check capabilities
        if command.action not in target_device.capabilities:
            status_msg = {
                "type": "command_status",
                "command_id": command.id,
                "status": "error",
                "error": "unsupported"
            }
            try:
                await sender.websocket.send_json(status_msg)
            except Exception as e:
                logger.warning(f"Failed to send unsupported error to {sender.device_id}: {e}")
            return

        # 4. Prepare future for awaiting result
        loop = asyncio.get_running_loop()
        fut: asyncio.Future = loop.create_future()
        async with self._lock:
            self._pending_commands[command.id] = fut

        # Send execute message to target
        execute_msg = {
            "type": "execute",
            "command_id": command.id,
            "action": command.action,
            "params": command.params,
            "from_device": sender.device_id
        }

        try:
            await target_device.websocket.send_json(execute_msg)
        except Exception as e:
            logger.warning(f"Failed to send execute to target {target_device.device_id}: {e}")
            async with self._lock:
                self._pending_commands.pop(command.id, None)
            try:
                await sender.websocket.send_json({
                    "type": "command_status",
                    "command_id": command.id,
                    "status": "offline"
                })
            except Exception:
                pass
            return

        # Notify sender that command was delivered to target
        delivered_msg = {
            "type": "command_status",
            "command_id": command.id,
            "status": "delivered"
        }
        try:
            await sender.websocket.send_json(delivered_msg)
        except Exception as e:
            logger.warning(f"Failed to send delivered status to {sender.device_id}: {e}")

        # 5. Await result with timeout
        try:
            result: WSResultMessage = await asyncio.wait_for(fut, timeout=timeout)
            outcome = _resolve_outcome(result)
            is_ok = outcome in ("done", "opened_ui")
            res_data = dict(result.data or {})
            response_msg = {
                "type": "command_status",
                "command_id": command.id,
                "status": "ok" if is_ok else "error",
                "outcome": outcome,
                "error": result.error or res_data.get("error"),
                "data": res_data,
            }
            await sender.websocket.send_json(response_msg)
        except TimeoutError:
            timeout_msg = {
                "type": "command_status",
                "command_id": command.id,
                "status": "error",
                "error": "timeout"
            }
            try:
                await sender.websocket.send_json(timeout_msg)
            except Exception as e:
                logger.warning(f"Failed to send timeout status to {sender.device_id}: {e}")
        except Exception as e:
            logger.exception(f"Unexpected error while awaiting command result: {e}")
            try:
                await sender.websocket.send_json({
                    "type": "command_status",
                    "command_id": command.id,
                    "status": "error",
                    "error": str(e)
                })
            except Exception:
                pass
        finally:
            async with self._lock:
                self._pending_commands.pop(command.id, None)

    async def handle_result(self, result: WSResultMessage):
        async with self._lock:
            fut = self._pending_commands.get(result.command_id)
            if fut and not fut.done():
                fut.set_result(result)

    async def execute_intent(
        self,
        user_id: str,
        sender_device_id: str,
        target: str,
        action: str,
        params: dict[str, Any],
        command_id: str | None = None,
        timeout: float = settings.COMMAND_TIMEOUT_SECONDS
    ) -> dict[str, Any]:
        cmd_id = command_id or f"cmd-{uuid.uuid4().hex[:8]}"
        dispatch_params = dict(params)

        # Phase 8 / Fix Pass: Never auto-dial emergency numbers; force dialer-only mode
        if action == "make_call":
            from hub.skills.calls import is_emergency_number, normalize_call_number
            raw_call_target = str(dispatch_params.get("number") or dispatch_params.get("recipient") or "")
            if is_emergency_number(raw_call_target):
                dispatch_params["number"] = normalize_call_number(raw_call_target)
                dispatch_params["dial_only"] = True
                dispatch_params["action_mode"] = "open_dialer_only"

        # Phase 7: Read mirrored notifications directly from Hub store
        if action == "read_notifications":
            from hub.notifications.store import notification_store
            app_filter = str(dispatch_params.get("app_name") or "").strip().lower()
            limit = int(dispatch_params.get("limit") or 5)
            items = notification_store.list_for_user(user_id, include_dismissed=False, limit=50)
            if app_filter:
                items = [
                    n for n in items
                    if app_filter in n.app_name.lower() or app_filter in n.package_name.lower()
                ]
            items = items[:limit]
            if not items:
                summary = "No notifications."
            else:
                parts = [f"{n.app_name} from {n.title or 'notification'}" for n in items]
                noun = "notification" if len(items) == 1 else "notifications"
                summary = f"{len(items)} {noun}: " + "; ".join(parts) + "."
            return {
                "command_id": cmd_id,
                "status": "ok",
                "outcome": "done",
                "data": {
                    "status": "done",
                    "count": len(items),
                    "summary": summary,
                    "notifications": [n.model_dump() for n in items],
                },
            }

        # Phase 7: Enforce SMS rate limits, short-code blocking, and E.164 normalization
        if action == "send_sms":
            from hub.skills.sms import normalize_e164, sms_rate_limiter
            raw_number = str(dispatch_params.get("number") or dispatch_params.get("recipient") or "")
            # Only check short-code blocking when recipient/number looks numeric
            if dispatch_params.get("number") or any(ch.isdigit() for ch in raw_number):
                ok_sms, sms_err = sms_rate_limiter.check_allowed(user_id, raw_number)
                if not ok_sms:
                    return {
                        "command_id": cmd_id,
                        "status": "error",
                        "error": sms_err,
                    }
                normalized = normalize_e164(raw_number)
                if normalized:
                    dispatch_params["number"] = normalized
            else:
                ok_sms, sms_err = sms_rate_limiter.check_allowed(user_id, "")
                # If blocked only because empty string looked like short-code, check quota explicitly
                if not ok_sms and "limit" in (sms_err or "").lower():
                    return {
                        "command_id": cmd_id,
                        "status": "error",
                        "error": sms_err,
                    }

        # 1. Resolve target
        target_device = await registry.resolve_target(
            user_id=user_id,
            sender_device_id=sender_device_id,
            target=target
        )

        if not target_device:
            return {
                "command_id": cmd_id,
                "status": "offline",
                "error": f"Target device '{target}' is offline"
            }

        if action not in target_device.capabilities:
            return {
                "command_id": cmd_id,
                "status": "error",
                "outcome": "unsupported",
                "error": f"{action} is not supported on {target_device.platform}",
                "data": {"status": "unsupported", "missing": action},
            }

        loop = asyncio.get_running_loop()
        fut: asyncio.Future = loop.create_future()
        async with self._lock:
            self._pending_commands[cmd_id] = fut

        execute_msg = {
            "type": "execute",
            "command_id": cmd_id,
            "action": action,
            "params": dispatch_params,
            "from_device": sender_device_id
        }

        try:
            await target_device.websocket.send_json(execute_msg)
        except Exception as e:
            logger.warning(f"Failed to send execute to target {target_device.device_id}: {e}")
            async with self._lock:
                self._pending_commands.pop(cmd_id, None)
            return {
                "command_id": cmd_id,
                "status": "offline",
                "error": "Target disconnected during delivery"
            }

        try:
            result: WSResultMessage = await asyncio.wait_for(fut, timeout=timeout)
            outcome = _resolve_outcome(result)
            is_ok = outcome in ("done", "opened_ui")
            if action == "send_sms" and is_ok:
                from hub.skills.sms import sms_rate_limiter
                target_id = str(dispatch_params.get("number") or dispatch_params.get("recipient") or "")
                sms_rate_limiter.record_sent(user_id, target_id)
            res_data = dict(result.data or {})
            if action == "make_call" and dispatch_params.get("dial_only"):
                res_data["dialer_only"] = True
                outcome = "opened_ui"
                res_data["status"] = "opened_ui"
            return {
                "command_id": cmd_id,
                "status": "ok" if is_ok else "error",
                "outcome": outcome,
                "error": result.error or res_data.get("error"),
                "data": res_data,
            }
        except TimeoutError:
            return {
                "command_id": cmd_id,
                "status": "error",
                "outcome": "failed",
                "error": "timeout"
            }
        except Exception as e:
            return {
                "command_id": cmd_id,
                "status": "error",
                "outcome": "failed",
                "error": str(e)
            }
        finally:
            async with self._lock:
                self._pending_commands.pop(cmd_id, None)

    async def execute_plan(
        self,
        user_id: str,
        sender_device_id: str,
        plan: list,
        start_step: int = 0,
        confirmed_indices: set[int] | None = None,
        goal: str = "",
    ) -> dict[str, Any]:
        from hub.agent.planner import agent_planner
        from hub.agent.trace import execution_trace_store
        from hub.agent.undo import undo_registry
        from hub.confirm import confirmation_gate

        exec_plan = agent_planner.build_plan(plan, user_id=user_id, goal=goal)
        trace = execution_trace_store.create_trace(
            user_id=user_id,
            goal=goal or " + ".join(s.intent.skill.name for s in exec_plan.steps),
            highest_risk=exec_plan.highest_risk,
        )
        preconfirmed = confirmed_indices or set()
        results = []
        undoable_steps = []

        for i in range(start_step, len(exec_plan.steps)):
            plan_step = exec_plan.steps[i]
            intent = plan_step.intent

            if plan_step.requires_confirmation and i not in preconfirmed:
                conf = confirmation_gate.create_confirmation(
                    user_id=user_id,
                    sender_device_id=sender_device_id,
                    intent=intent,
                    remaining_plan=plan[i + 1:],
                )
                execution_trace_store.append_step(
                    trace_id=trace.trace_id,
                    step_index=i + 1,
                    skill_name=intent.skill.name,
                    target_device=intent.target_device,
                    risk_tier=plan_step.risk_tier,
                    confirmation_level=plan_step.confirmation_level,
                    params=intent.params,
                    status="awaiting_confirmation",
                )
                execution_trace_store.set_status(trace.trace_id, "awaiting_confirmation")
                return {
                    "status": "confirm_required",
                    "confirmation_id": conf.id,
                    "confirmation_level": plan_step.confirmation_level,
                    "prompt": conf.prompt,
                    "paused_at_step": i + 1,
                    "skill": intent.skill.name,
                    "target": intent.target_device,
                    "params": intent.params,
                    "completed_steps": results,
                    "trace_id": trace.trace_id,
                    "highest_risk": exec_plan.highest_risk,
                }

            res = await self.execute_intent(
                user_id=user_id,
                sender_device_id=sender_device_id,
                target=intent.target_device,
                action=intent.skill.get_action_name(),
                params=intent.params,
            )

            is_ok = res.get("status") == "ok"
            undo_action = (
                undo_registry.build_undo_action(
                    skill_name=intent.skill.name,
                    target_device=intent.target_device,
                    params=intent.params,
                    result=res,
                )
                if is_ok and plan_step.risk_tier == "reversible"
                else None
            )

            execution_trace_store.append_step(
                trace_id=trace.trace_id,
                step_index=i + 1,
                skill_name=intent.skill.name,
                target_device=intent.target_device,
                risk_tier=plan_step.risk_tier,
                confirmation_level=plan_step.confirmation_level,
                params=intent.params,
                status="ok" if is_ok else "failed",
                outcome=res.get("outcome"),
                error=None if is_ok else str(res.get("error") or res.get("status") or "failed"),
                undo_action=undo_action,
            )

            step_record = {
                "step": i + 1,
                "skill": intent.skill.name,
                "risk_tier": plan_step.risk_tier,
                "undoable": undo_action is not None,
                "result": res,
            }
            if undo_action is not None:
                step_record["undo_description"] = undo_action.description
                undoable_steps.append({
                    "step": i + 1,
                    "skill": intent.skill.name,
                    "description": undo_action.description,
                })
            results.append(step_record)

            if not is_ok:
                execution_trace_store.set_status(trace.trace_id, "failed")
                return {
                    "status": "failed",
                    "outcome": res.get("outcome", "failed"),
                    "failed_step": i + 1,
                    "skill": intent.skill.name,
                    "error": res.get("error") or res.get("status"),
                    "completed_steps": results,
                    "trace_id": trace.trace_id,
                    "highest_risk": exec_plan.highest_risk,
                }

        execution_trace_store.set_status(trace.trace_id, "ok")
        return {
            "status": "ok",
            "completed_steps": results,
            "trace_id": trace.trace_id,
            "highest_risk": exec_plan.highest_risk,
            "undoable_steps": undoable_steps,
        }

    async def undo_trace(
        self,
        trace_id: str,
        user_id: str,
        sender_device_id: str,
        step_index: int | None = None,
    ) -> dict[str, Any]:
        from hub.agent.trace import execution_trace_store

        trace = execution_trace_store.get_trace(trace_id, user_id)
        if not trace:
            return {"status": "not_found", "trace_id": trace_id, "undone_steps": []}

        candidates = [
            s
            for s in reversed(trace.steps)
            if s.status == "ok"
            and not s.undone
            and s.undo_action is not None
            and (step_index is None or s.step_index == step_index)
        ]
        if not candidates:
            return {"status": "nothing_to_undo", "trace_id": trace_id, "undone_steps": []}

        undone_steps = []
        for step in candidates:
            ua = step.undo_action
            if ua is None:
                continue
            res = await self.execute_intent(
                user_id=user_id,
                sender_device_id=sender_device_id,
                target=ua.target_device,
                action=ua.action,
                params=ua.params,
            )
            if res.get("status") == "ok":
                step.undone = True
                step.status = "undone"
                undone_steps.append({
                    "step": step.step_index,
                    "skill": step.skill_name,
                    "undo_action": ua.skill_name,
                    "description": ua.description,
                })
            else:
                return {
                    "status": "failed",
                    "trace_id": trace_id,
                    "failed_step": step.step_index,
                    "error": res.get("error") or res.get("status"),
                    "undone_steps": undone_steps,
                }

        remaining_undoable = any(
            s.status == "ok" and not s.undone and s.undo_action is not None
            for s in trace.steps
        )
        execution_trace_store.set_status(
            trace.trace_id,
            "partially_undone" if remaining_undoable else "undone",
        )
        return {
            "status": "ok",
            "trace_id": trace_id,
            "undone_steps": undone_steps,
        }

command_router = CommandRouter()

