import logging

from fastapi import APIRouter, Depends, HTTPException, status

from hub.auth import get_current_device
from hub.confirm import confirmation_gate
from hub.db import Device
from hub.dialog import dialog_manager
from hub.router import command_router
from hub.schemas import (
    CancelRequestPayload,
    ConfirmRequestPayload,
    TextCommandRequest,
    TextCommandResponse,
)

logger = logging.getLogger(__name__)

router = APIRouter(prefix="/command", tags=["commands"])

@router.post("/text", response_model=TextCommandResponse)
async def process_text_command(
    payload: TextCommandRequest,
    current_device: Device = Depends(get_current_device)
):
    turn_result = await dialog_manager.process_user_text(
        user_id=current_device.user_id,
        text=payload.text,
        sender_platform=current_device.platform,
        sender_device_id=current_device.id
    )

    if turn_result.type == "unknown":
        return TextCommandResponse(
            status="unknown",
            error=turn_result.message or "Unknown command"
        )

    if turn_result.type == "error":
        intent_dict = None
        if turn_result.intent:
            intent_dict = {
                "skill": turn_result.intent.skill.name,
                "target": turn_result.intent.target_device,
                "params": turn_result.intent.params
            }
        return TextCommandResponse(
            status="failed",
            intent=intent_dict,
            error=turn_result.error
        )

    if turn_result.type == "clarify":
        intent_dict = {
            "skill": turn_result.intent.skill.name,
            "target": turn_result.intent.target_device,
            "params": turn_result.intent.params
        }
        return TextCommandResponse(
            status="clarify",
            intent=intent_dict,
            question=turn_result.question,
            missing_slots=turn_result.missing_slots
        )

    if turn_result.type == "ready":
        intent = turn_result.intent
        intent_dict = {
            "skill": intent.skill.name,
            "target": intent.target_device,
            "params": intent.params
        }

        # Check if first step requires confirmation
        if intent.requires_confirmation:
            conf = confirmation_gate.create_confirmation(
                user_id=current_device.user_id,
                sender_device_id=current_device.id,
                intent=intent,
                remaining_plan=turn_result.plan[1:]
            )
            return TextCommandResponse(
                status="confirm_required",
                intent=intent_dict,
                confirmation_id=conf.id,
                confirmation_level=intent.confirmation_level,
                prompt=conf.prompt
            )

        # No confirmation required for step 1, execute plan (still enforces later step gates)
        plan = turn_result.plan or [intent]
        exec_res = await command_router.execute_plan(
            user_id=current_device.user_id,
            sender_device_id=current_device.id,
            plan=plan,
            goal=payload.text,
        )

        if exec_res.get("status") == "confirm_required":
            return TextCommandResponse(
                status="confirm_required",
                intent={
                    "skill": exec_res.get("skill"),
                    "target": exec_res.get("target"),
                    "params": exec_res.get("params") or {},
                },
                confirmation_id=exec_res.get("confirmation_id"),
                confirmation_level=exec_res.get("confirmation_level"),
                prompt=exec_res.get("prompt"),
                result=exec_res,
            )

        if exec_res.get("status") == "ok":
            return TextCommandResponse(
                status="executed",
                intent=intent_dict,
                result=exec_res
            )
        else:
            return TextCommandResponse(
                status="failed",
                intent=intent_dict,
                result=exec_res,
                error=exec_res.get("error")
            )

    return TextCommandResponse(
        status="failed",
        error="Unhandled dialog state"
    )

@router.post("/confirm", response_model=TextCommandResponse)
async def confirm_command(
    payload: ConfirmRequestPayload,
    current_device: Device = Depends(get_current_device)
):
    ok, record, msg = confirmation_gate.confirm(
        confirmation_id=payload.confirmation_id,
        user_id=current_device.user_id
    )
    if not ok or not record:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=msg
        )

    intent_dict = {
        "skill": record.intent.skill.name,
        "target": record.intent.target_device,
        "params": record.intent.params
    }

    # Execute the confirmed intent and any remaining plan
    plan = [record.intent] + record.remaining_plan
    exec_res = await command_router.execute_plan(
        user_id=current_device.user_id,
        sender_device_id=current_device.id,
        plan=plan,
        confirmed_indices={0},
    )

    if exec_res.get("status") == "confirm_required":
        return TextCommandResponse(
            status="confirm_required",
            intent={
                "skill": exec_res.get("skill"),
                "target": exec_res.get("target"),
                "params": exec_res.get("params") or {},
            },
            confirmation_id=exec_res.get("confirmation_id"),
            confirmation_level=exec_res.get("confirmation_level"),
            prompt=exec_res.get("prompt"),
            result=exec_res,
        )

    if exec_res.get("status") == "ok":
        return TextCommandResponse(
            status="executed",
            intent=intent_dict,
            result=exec_res
        )
    else:
        return TextCommandResponse(
            status="failed",
            intent=intent_dict,
            result=exec_res,
            error=exec_res.get("error")
        )

@router.post("/cancel")
async def cancel_command(
    payload: CancelRequestPayload,
    current_device: Device = Depends(get_current_device)
):
    ok, _record, msg = confirmation_gate.cancel(
        confirmation_id=payload.confirmation_id,
        user_id=current_device.user_id
    )
    if not ok:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=msg
        )
    return {"status": "cancelled", "confirmation_id": payload.confirmation_id}


@router.get("/traces")
async def list_execution_traces(
    limit: int = 20,
    current_device: Device = Depends(get_current_device),
):
    from hub.agent.trace import execution_trace_store
    traces = execution_trace_store.list_traces(current_device.user_id, limit=limit)
    return {"traces": [t.to_public_dict() for t in traces]}


@router.get("/traces/{trace_id}")
async def get_execution_trace(
    trace_id: str,
    current_device: Device = Depends(get_current_device),
):
    from hub.agent.trace import execution_trace_store
    trace = execution_trace_store.get_trace(trace_id, current_device.user_id)
    if not trace:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Trace not found",
        )
    return trace.to_public_dict()


@router.post("/undo/{trace_id}")
async def undo_execution_trace(
    trace_id: str,
    step: int | None = None,
    current_device: Device = Depends(get_current_device),
):
    res = await command_router.undo_trace(
        trace_id=trace_id,
        user_id=current_device.user_id,
        sender_device_id=current_device.id,
        step_index=step,
    )
    if res.get("status") == "not_found":
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Trace not found",
        )
    return res
