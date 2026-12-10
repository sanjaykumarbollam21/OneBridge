from datetime import datetime
from typing import Any, Literal

from pydantic import BaseModel, Field


# REST schemas
class RegisterFirstDeviceRequest(BaseModel):
    device_name: str = Field(..., min_length=1)
    platform: str = Field(..., min_length=1)  # "android", "windows", etc.
    capabilities: list[str] = Field(default_factory=list)
    user_id: str | None = None

class DeviceAuthResponse(BaseModel):
    user_id: str
    device_id: str
    token: str

class PairStartResponse(BaseModel):
    code: str
    expires_at: datetime
    qr_payload: str
    qr_image: str | None = None

class DesktopSessionStartRequest(BaseModel):
    device_name: str = Field(..., min_length=1)
    platform: str = Field(default="windows", min_length=1)
    capabilities: list[str] = Field(default_factory=list)


class DesktopSessionStartResponse(BaseModel):
    session_id: str
    poll_secret: str
    expires_at: datetime
    qr_payload: str


class DesktopSessionFulfillRequest(BaseModel):
    session_id: str = Field(..., min_length=1)


class DesktopSessionPollResponse(BaseModel):
    status: Literal["pending", "paired"]
    user_id: str | None = None
    device_id: str | None = None
    token: str | None = None


class PairCompleteRequest(BaseModel):
    code: str = Field(..., min_length=1)
    device_name: str = Field(..., min_length=1)
    platform: str = Field(..., min_length=1)
    capabilities: list[str] = Field(default_factory=list)
    current_device_id: str | None = None

class OnlineDeviceSchema(BaseModel):
    id: str
    name: str
    platform: str
    capabilities: list[str]

# WebSocket schemas
class WSHeartbeatMessage(BaseModel):
    type: Literal["heartbeat"] = "heartbeat"

class WSCommandMessage(BaseModel):
    type: Literal["command"] = "command"
    id: str
    action: str
    target: str
    params: dict[str, Any] = Field(default_factory=dict)

ResultStatus = Literal["done", "opened_ui", "unsupported", "permission_missing", "failed"]


class WSResultMessage(BaseModel):
    type: Literal["result"] = "result"
    command_id: str
    status: Literal["ok", "error", "done", "opened_ui", "unsupported", "permission_missing", "failed"]
    outcome: ResultStatus | None = None
    error: str | None = None
    data: dict[str, Any] = Field(default_factory=dict)

class WSExecuteMessage(BaseModel):
    type: Literal["execute"] = "execute"
    command_id: str
    action: str
    params: dict[str, Any] = Field(default_factory=dict)
    from_device: str

class WSCommandStatusMessage(BaseModel):
    type: Literal["command_status"] = "command_status"
    command_id: str
    status: Literal["delivered", "ok", "error", "offline"]
    error: str | None = None
    data: dict[str, Any] | None = None

class WSDevicesMessage(BaseModel):
    type: Literal["devices"] = "devices"
    online: list[OnlineDeviceSchema]

# Phase 2: Text Commands & Confirmation schemas
class TextCommandRequest(BaseModel):
    text: str = Field(..., min_length=1)

class TextCommandResponse(BaseModel):
    status: Literal["executed", "clarify", "confirm_required", "failed", "unknown"]
    intent: dict[str, Any] | None = None
    question: str | None = None
    missing_slots: list[str] | None = None
    confirmation_id: str | None = None
    confirmation_level: str | None = None
    prompt: str | None = None
    result: dict[str, Any] | None = None
    error: str | None = None

class ConfirmRequestPayload(BaseModel):
    confirmation_id: str = Field(..., min_length=1)

class CancelRequestPayload(BaseModel):
    confirmation_id: str = Field(..., min_length=1)

class WSConfirmRequestMessage(BaseModel):
    type: Literal["confirm_request"] = "confirm_request"
    confirmation_id: str
    confirmation_level: str = "hard"
    skill: str
    target: str
    params: dict[str, Any]
    prompt: str

class WSConfirmMessage(BaseModel):
    type: Literal["confirm"] = "confirm"
    confirmation_id: str

class WSCancelMessage(BaseModel):
    type: Literal["cancel"] = "cancel"
    confirmation_id: str

class WSClarifyMessage(BaseModel):
    type: Literal["clarify"] = "clarify"
    question: str
    missing_slots: list[str]

