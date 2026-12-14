from typing import Literal

from pydantic import BaseModel, Field

from hub.skills.base import Skill, skill_registry
from hub.skills.files import HARD_CONFIRM_EXTENSIONS


# --- toggle_dnd ---
class ToggleDNDParams(BaseModel):
    state: Literal["on", "off", "toggle"] = Field(default="toggle", description="Do Not Disturb state")


class ToggleDNDSkill(Skill):
    name = "toggle_dnd"
    description = "Turn Do Not Disturb mode on or off"
    parameters = ToggleDNDParams
    supported_platforms = ["android", "windows"]
    default_target = "phone"
    confirmation = "none"
    action = "toggle_dnd"


# --- quick_settings ---
class QuickSettingsParams(BaseModel):
    setting: Literal[
        "wifi",
        "bluetooth",
        "data",
        "mobile_data",
        "brightness",
        "hotspot",
        "airplane_mode",
        "battery_saver",
        "auto_rotate",
    ] = Field(..., description="Quick setting toggle or level to adjust")
    state: Literal["on", "off", "toggle"] | None = Field(default="toggle", description="Target state")
    value: int | None = Field(None, ge=0, le=100, description="Numeric value for brightness (0-100)")


class QuickSettingsSkill(Skill):
    name = "quick_settings"
    description = "Toggle Wi-Fi, Bluetooth, Hotspot, Brightness, or Battery Saver"
    parameters = QuickSettingsParams
    supported_platforms = ["android", "windows"]
    default_target = "phone"
    confirmation = "none"
    action = "quick_settings"


# --- media_control ---
class MediaControlParams(BaseModel):
    command: Literal["play", "pause", "toggle", "next", "previous", "stop", "mute", "unmute"] = Field(
        ...,
        description="Media playback control command",
    )


class MediaControlSkill(Skill):
    name = "media_control"
    description = "Control media playback (play, pause, next, previous, mute)"
    parameters = MediaControlParams
    supported_platforms = ["windows", "android"]
    default_target = "self"
    confirmation = "none"
    action = "media_control"


# --- pc_file_and_system ---
HARD_CONFIRM_PC_OPS = {"shutdown", "restart", "sleep"}


class PCFileAndSystemParams(BaseModel):
    operation: Literal[
        "screenshot",
        "shutdown",
        "restart",
        "sleep",
        "open_folder",
        "open_file",
        "disk_usage",
        "battery_status",
        "list_processes",
        "show_desktop",
        "minimize_window",
        "maximize_window",
        "snap_left",
        "snap_right",
        "sleep_display",
    ] = Field(..., description="Windows PC system, window, or file utility operation")
    path: str | None = Field(None, description="Folder name, file query, or safe relative path")


class PCFileAndSystemSkill(Skill):
    name = "pc_file_and_system"
    description = "Perform Windows PC system actions (screenshot, disk usage, battery, folders, power)"
    parameters = PCFileAndSystemParams
    supported_platforms = ["windows"]
    default_target = "pc"
    confirmation = "none"
    action = "pc_file_and_system"

    def get_confirmation_level(self, params: dict) -> str:
        op = str(params.get("operation") or "").lower()
        if op in HARD_CONFIRM_PC_OPS:
            return "hard"
        if op == "open_file":
            target = str(params.get("path") or "").strip().lower()
            if any(target.endswith(ext) or f"{ext} " in target for ext in HARD_CONFIRM_EXTENSIONS):
                return "hard"
        return "none"


class GetBatteryParams(BaseModel):
    pass


class GetBatterySkill(Skill):
    name = "get_battery"
    description = "Get read-only battery percentage, charging status, and Wi-Fi state from the phone"
    parameters = GetBatteryParams
    supported_platforms = ["android"]
    default_target = "phone"
    confirmation = "none"
    action = "get_battery"


def register_device_control_skills() -> None:
    skill_registry.register(ToggleDNDSkill())
    skill_registry.register(QuickSettingsSkill())
    skill_registry.register(MediaControlSkill())
    skill_registry.register(PCFileAndSystemSkill())
    skill_registry.register(GetBatterySkill())
