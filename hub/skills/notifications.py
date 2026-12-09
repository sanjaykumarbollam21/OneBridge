from pydantic import BaseModel, Field

from hub.skills.base import Skill, skill_registry


class ReadNotificationsParams(BaseModel):
    app_name: str | None = Field(None, description="Optional app name filter (e.g. WhatsApp)")
    limit: int = Field(default=5, ge=1, le=20, description="Maximum number of notifications to read")


class ReadNotificationsSkill(Skill):
    name = "read_notifications"
    description = "Read a spoken summary of mirrored phone notifications"
    parameters = ReadNotificationsParams
    supported_platforms = ["windows", "android"]
    default_target = "self"
    confirmation = "none"
    action = "read_notifications"


class ReplyToNotificationParams(BaseModel):
    notification_id: str | None = Field(None, description="Notification ID to reply to (defaults to latest)")
    app_name: str | None = Field(None, description="Optional app name or sender to match")
    reply_text: str = Field(..., min_length=1, description="Inline reply message text")


class ReplyToNotificationSkill(Skill):
    name = "reply_to_notification"
    description = "Reply inline to a mirrored phone notification"
    parameters = ReplyToNotificationParams
    supported_platforms = ["android"]
    default_target = "phone"
    confirmation = "soft"
    action = "reply_to_notification"


class DismissNotificationParams(BaseModel):
    notification_id: str | None = Field(None, description="Notification ID to dismiss")
    app_name: str | None = Field(None, description="Optional app name filter")


class DismissNotificationSkill(Skill):
    name = "dismiss_notification"
    description = "Dismiss a mirrored notification from the phone and PC"
    parameters = DismissNotificationParams
    supported_platforms = ["android"]
    default_target = "phone"
    confirmation = "none"
    action = "dismiss_notification"


class ClearNotificationsParams(BaseModel):
    pass


class ClearNotificationsSkill(Skill):
    name = "clear_notifications"
    description = "Dismiss all currently mirrored notifications for the user"
    parameters = ClearNotificationsParams
    supported_platforms = ["android"]
    default_target = "phone"
    confirmation = "none"
    action = "clear_notifications"


def register_notification_skills() -> None:
    skill_registry.register(ReadNotificationsSkill())
    skill_registry.register(ReplyToNotificationSkill())
    skill_registry.register(DismissNotificationSkill())
    skill_registry.register(ClearNotificationsSkill())
