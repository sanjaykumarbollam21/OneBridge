from typing import Any

from pydantic import BaseModel, Field


class NotificationItem(BaseModel):
    id: str = Field(..., min_length=1)
    user_id: str = ""
    device_id: str = ""
    package_name: str = Field(..., min_length=1)
    app_name: str = ""
    title: str = ""
    body: str = ""
    timestamp: float = 0.0
    can_reply: bool = False
    actions: list[str] = Field(default_factory=list)
    dismissed: bool = False
    category: str = "general"


class NotificationActionRequest(BaseModel):
    action: str = Field(..., pattern="^(reply|dismiss)$")
    reply_text: str | None = None


class NotificationAllowlistPayload(BaseModel):
    packages: list[str] = Field(default_factory=list)
    extra: dict[str, Any] = Field(default_factory=dict)
