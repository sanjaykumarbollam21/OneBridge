from dataclasses import dataclass
from typing import Any, Protocol

from hub.agent.policy import classify_skill_risk


@dataclass
class UndoAction:
    skill_name: str
    action: str
    target_device: str
    params: dict[str, Any]
    description: str


class UndoHook(Protocol):
    def __call__(
        self,
        skill_name: str,
        target_device: str,
        params: dict[str, Any],
        pre_state: dict[str, Any] | None = None,
        result: dict[str, Any] | None = None,
    ) -> UndoAction | None:
        ...


def _flip_on_off(val: Any) -> str | None:
    norm = str(val or "").strip().lower()
    if norm == "on":
        return "off"
    if norm == "off":
        return "on"
    return None


def _undo_toggle_dnd(
    skill_name: str,
    target_device: str,
    params: dict[str, Any],
    pre_state: dict[str, Any] | None = None,
    result: dict[str, Any] | None = None,
) -> UndoAction | None:
    prev = (pre_state or {}).get("state") or ((result or {}).get("data") or {}).get("previous_state")
    inv = str(prev) if prev in ("on", "off") else _flip_on_off(params.get("state"))
    if not inv:
        return None
    return UndoAction(
        skill_name="toggle_dnd",
        action="toggle_dnd",
        target_device=target_device,
        params={"state": inv},
        description=f"Turn Do Not Disturb {inv}",
    )


def _undo_toggle_flashlight(
    skill_name: str,
    target_device: str,
    params: dict[str, Any],
    pre_state: dict[str, Any] | None = None,
    result: dict[str, Any] | None = None,
) -> UndoAction | None:
    prev = (pre_state or {}).get("state") or ((result or {}).get("data") or {}).get("previous_state")
    inv = str(prev) if prev in ("on", "off") else _flip_on_off(params.get("state"))
    if not inv:
        return None
    return UndoAction(
        skill_name="toggle_flashlight",
        action="toggle_flashlight",
        target_device=target_device,
        params={"state": inv},
        description=f"Turn flashlight {inv}",
    )


def _undo_quick_settings(
    skill_name: str,
    target_device: str,
    params: dict[str, Any],
    pre_state: dict[str, Any] | None = None,
    result: dict[str, Any] | None = None,
) -> UndoAction | None:
    setting = str(params.get("setting") or "").strip().lower()
    if setting in ("wifi", "bluetooth", "mobile_data", "flashlight", "hotspot"):
        prev = (pre_state or {}).get("state") or ((result or {}).get("data") or {}).get("previous_state")
        inv = str(prev) if prev in ("on", "off") else _flip_on_off(params.get("state"))
        if not inv:
            return None
        return UndoAction(
            skill_name="quick_settings",
            action="quick_settings",
            target_device=target_device,
            params={"setting": setting, "state": inv},
            description=f"Set {setting} {inv}",
        )
    if setting == "brightness":
        prev_val = (pre_state or {}).get("previous_value")
        if prev_val is None:
            prev_val = ((result or {}).get("data") or {}).get("previous_value")
        if prev_val is not None:
            return UndoAction(
                skill_name="quick_settings",
                action="quick_settings",
                target_device=target_device,
                params={"setting": "brightness", "value": int(prev_val)},
                description=f"Restore brightness to {int(prev_val)}%",
            )
    return None


def _undo_media_control(
    skill_name: str,
    target_device: str,
    params: dict[str, Any],
    pre_state: dict[str, Any] | None = None,
    result: dict[str, Any] | None = None,
) -> UndoAction | None:
    action = str(params.get("action") or "").strip().lower()
    inverse_map = {
        "pause": "play",
        "play": "pause",
        "next": "previous",
        "previous": "next",
    }
    inv = inverse_map.get(action)
    if not inv:
        return None
    return UndoAction(
        skill_name="media_control",
        action="media_control",
        target_device=target_device,
        params={"action": inv},
        description=f"Media {inv}",
    )


def _undo_set_volume(
    skill_name: str,
    target_device: str,
    params: dict[str, Any],
    pre_state: dict[str, Any] | None = None,
    result: dict[str, Any] | None = None,
) -> UndoAction | None:
    prev_level = (pre_state or {}).get("previous_level")
    if prev_level is None:
        prev_level = ((result or {}).get("data") or {}).get("previous_level")
    if prev_level is None:
        return None
    return UndoAction(
        skill_name="set_volume",
        action="set_volume",
        target_device=target_device,
        params={"level": int(prev_level)},
        description=f"Restore volume to {int(prev_level)}%",
    )


def _undo_remember(
    skill_name: str,
    target_device: str,
    params: dict[str, Any],
    pre_state: dict[str, Any] | None = None,
    result: dict[str, Any] | None = None,
) -> UndoAction | None:
    fact = str(params.get("fact") or "").strip()
    if not fact:
        return None
    return UndoAction(
        skill_name="forget",
        action="forget",
        target_device=target_device,
        params={"query": fact},
        description="Forget remembered fact",
    )


class UndoRegistry:
    """Registry of reversible undo hook builders keyed by skill name."""

    def __init__(self):
        self._hooks: dict[str, UndoHook] = {}
        self.register_hook("toggle_dnd", _undo_toggle_dnd)
        self.register_hook("toggle_flashlight", _undo_toggle_flashlight)
        self.register_hook("quick_settings", _undo_quick_settings)
        self.register_hook("media_control", _undo_media_control)
        self.register_hook("set_volume", _undo_set_volume)
        self.register_hook("remember", _undo_remember)

    def register_hook(self, skill_name: str, hook: UndoHook) -> None:
        self._hooks[skill_name.strip().lower()] = hook

    def has_hook(self, skill_name: str) -> bool:
        return skill_name.strip().lower() in self._hooks

    def build_undo_action(
        self,
        skill_name: str,
        target_device: str,
        params: dict[str, Any],
        pre_state: dict[str, Any] | None = None,
        result: dict[str, Any] | None = None,
    ) -> UndoAction | None:
        tier = classify_skill_risk(skill_name, params)
        if tier != "reversible":
            return None
        hook = self._hooks.get(skill_name.strip().lower())
        if hook is None:
            return None
        return hook(skill_name, target_device, dict(params), pre_state=pre_state, result=result)


undo_registry = UndoRegistry()
