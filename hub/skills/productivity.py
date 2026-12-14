from typing import Literal
from urllib.parse import urlparse

from pydantic import BaseModel, Field, field_validator

from hub.skills.base import Skill, skill_registry


# --- set_timer ---
class SetTimerParams(BaseModel):
    duration: str = Field(..., min_length=1, description="Timer duration, e.g. '5 minutes', '90 seconds'")
    label: str | None = Field(None, description="Optional label for the timer")


class SetTimerSkill(Skill):
    name = "set_timer"
    description = "Set a countdown timer on phone or PC"
    parameters = SetTimerParams
    supported_platforms = ["windows", "android"]
    default_target = "self"
    confirmation = "none"
    action = "set_timer"


# --- add_calendar_event ---
class AddCalendarEventParams(BaseModel):
    title: str = Field(..., min_length=1, description="Title of the calendar event")
    start_time: str = Field(..., min_length=1, description="Start date/time, e.g. 'tomorrow 10 am'")
    end_time: str | None = Field(None, description="Optional end date/time")
    location: str | None = Field(None, description="Optional event location")


class AddCalendarEventSkill(Skill):
    name = "add_calendar_event"
    description = "Add an event or meeting to the user's calendar"
    parameters = AddCalendarEventParams
    supported_platforms = ["android", "windows"]
    default_target = "phone"
    confirmation = "soft"
    action = "add_calendar_event"


# --- navigate_to ---
class NavigateToParams(BaseModel):
    destination: str = Field(..., min_length=1, description="Destination address or place name")
    mode: Literal["driving", "walking", "transit", "bicycling"] = Field(
        default="driving",
        description="Travel mode",
    )


class NavigateToSkill(Skill):
    name = "navigate_to"
    description = "Start turn-by-turn navigation to a destination on phone"
    parameters = NavigateToParams
    supported_platforms = ["android"]
    default_target = "phone"
    confirmation = "none"
    action = "navigate_to"


# --- web_search ---
class WebSearchParams(BaseModel):
    query: str = Field(..., min_length=1, description="Search query")
    engine: Literal["google", "duckduckgo", "bing", "youtube"] = Field(
        default="google",
        description="Search engine to open",
    )


class WebSearchSkill(Skill):
    name = "web_search"
    description = "Search the web on PC or phone browser"
    parameters = WebSearchParams
    supported_platforms = ["windows", "android"]
    default_target = "self"
    confirmation = "none"
    action = "web_search"


def sanitize_web_url(raw_url: str) -> str:
    raw = str(raw_url or "").strip().rstrip(".,;!?")
    if not raw or any(ch.isspace() for ch in raw):
        raise ValueError("Invalid website URL")
    lower = raw.lower()
    if lower.startswith(("javascript:", "file:", "data:", "vbscript:", "ms-")):
        raise ValueError("Unsupported URL scheme")
    candidate = raw if "://" in raw else f"https://{raw}"
    parsed = urlparse(candidate)
    if parsed.scheme not in ("http", "https") or not parsed.netloc:
        raise ValueError("URL must use http or https with a valid host")
    if "." not in parsed.netloc and not parsed.netloc.startswith("localhost"):
        raise ValueError("Website host must be a valid domain")
    return candidate


# --- open_website ---
class OpenWebsiteParams(BaseModel):
    url: str = Field(..., min_length=1, description="Website domain or URL to open (http/https)")

    @field_validator("url")
    @classmethod
    def _validate_url(cls, v: str) -> str:
        return sanitize_web_url(v)


class OpenWebsiteSkill(Skill):
    name = "open_website"
    description = "Open a website URL in the browser on PC or phone"
    parameters = OpenWebsiteParams
    supported_platforms = ["windows", "android"]
    default_target = "self"
    confirmation = "none"
    action = "open_website"


def register_productivity_skills() -> None:
    skill_registry.register(SetTimerSkill())
    skill_registry.register(AddCalendarEventSkill())
    skill_registry.register(NavigateToSkill())
    skill_registry.register(WebSearchSkill())
    skill_registry.register(OpenWebsiteSkill())
