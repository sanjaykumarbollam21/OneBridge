import pytest

from hub.intent.resolver import intent_resolver
from hub.intent.rules import load_yaml_patterns, match_rules
from hub.skills import init_skills
from hub.skills.base import skill_registry


@pytest.fixture(autouse=True)
def ensure_skills():
    init_skills()


def test_phase8_skills_registered_and_valid():
    phase8_names = [
        "make_call",
        "send_whatsapp",
        "set_timer",
        "toggle_dnd",
        "quick_settings",
        "media_control",
        "add_calendar_event",
        "navigate_to",
        "web_search",
        "pc_file_and_system",
    ]
    for name in phase8_names:
        sk = skill_registry.get(name)
        assert sk is not None, f"Phase 8 skill '{name}' missing"

    # Confirmation levels
    assert skill_registry.get("make_call").confirmation == "hard"
    assert skill_registry.get("send_whatsapp").confirmation == "hard"
    assert skill_registry.get("add_calendar_event").confirmation == "soft"
    assert skill_registry.get("set_timer").confirmation == "none"

    pc_skill = skill_registry.get("pc_file_and_system")
    assert pc_skill.get_confirmation_level({"operation": "screenshot"}) == "none"
    assert pc_skill.get_confirmation_level({"operation": "shutdown"}) == "hard"
    assert pc_skill.get_confirmation_level({"operation": "restart"}) == "hard"


def test_yaml_patterns_loaded():
    patterns = load_yaml_patterns(force_reload=True)
    assert len(patterns) >= 25


@pytest.mark.parametrize(
    ("phrase", "expected_skill", "expected_params"),
    [
        ("call Mom", "make_call", {"recipient": "Mom"}),
        ("Mom ko call karo", "make_call", {"recipient": "Mom"}),
        ("send whatsapp to Alice saying reaching in 10 mins", "send_whatsapp", {"recipient": "Alice", "message": "reaching in 10 mins"}),
        ("set a timer for 5 minutes", "set_timer", {"duration": "5 minutes"}),
        ("10 minutes ka timer lagao", "set_timer", {"duration": "10 minutes"}),
        ("turn on do not disturb", "toggle_dnd", {"state": "on"}),
        ("dnd band karo", "toggle_dnd", {"state": "off"}),
        ("turn on wifi", "quick_settings", {"setting": "wifi", "state": "on"}),
        ("turn on mobile data", "quick_settings", {"setting": "data", "state": "on"}),
        ("mobile data off karo", "quick_settings", {"setting": "data", "state": "off"}),
        ("set brightness to 75", "quick_settings", {"setting": "brightness", "value": 75}),
        ("pause music", "media_control", {"command": "pause"}),
        ("agla gaana", "media_control", {"command": "next"}),
        ("add calendar event Design Review at 4 pm", "add_calendar_event", {"title": "Design Review", "start_time": "4 pm"}),
        ("navigate to Bangalore Airport", "navigate_to", {"destination": "Bangalore Airport"}),
        ("search google for FastAPI websockets", "web_search", {"engine": "google", "query": "FastAPI websockets"}),
        ("take a screenshot", "pc_file_and_system", {"operation": "screenshot"}),
        ("open downloads folder", "pc_file_and_system", {"operation": "open_folder", "path": "downloads"}),
        ("pc lock karo", "lock_device", {}),
        ("torch jalao", "toggle_flashlight", {"state": "on"}),
    ],
)
def test_english_and_hinglish_rule_matching(phrase, expected_skill, expected_params):
    m = match_rules(phrase)
    assert m is not None, f"Failed to match phrase: {phrase}"
    assert m.skill_name == expected_skill
    for k, v in expected_params.items():
        assert m.params.get(k) == v


@pytest.mark.asyncio
async def test_phase8_intent_resolution_targets_and_confirmation():
    res_pc = await intent_resolver.resolve("shutdown pc", sender_platform="android")
    assert len(res_pc) == 1
    assert res_pc[0].skill.name == "pc_file_and_system"
    assert res_pc[0].target_platform == "windows"
    assert res_pc[0].confirmation_level == "hard"

    res_shot = await intent_resolver.resolve("take a screenshot", sender_platform="android")
    assert len(res_shot) == 1
    assert res_shot[0].target_platform == "windows"
    assert res_shot[0].confirmation_level == "none"

    res_nav = await intent_resolver.resolve("navigate to MG Road", sender_platform="windows")
    assert len(res_nav) == 1
    assert res_nav[0].target_platform == "android"


@pytest.mark.asyncio
async def test_make_call_blocks_emergency_numbers_and_whatsapp_reply_wording():
    from hub.router import command_router
    from hub.voice.ws_voice import format_execution_reply

    for emergency in ("112", "911", "100", "999"):
        res = await command_router.execute_intent(
            user_id="u-emerg",
            sender_device_id="dev-1",
            target="android",
            action="make_call",
            params={"recipient": emergency, "number": emergency},
        )
        assert res["status"] == "error"
        assert "Emergency" in res["error"]

    wa_reply = format_execution_reply(
        "send_whatsapp",
        "android",
        {"status": "ok", "completed_steps": [{"result": {"status": "ok", "data": {"opened_whatsapp": True}}}]},
        confirmed=True,
    )
    assert "Opened WhatsApp chat" in wa_reply
    assert "sent" not in wa_reply.lower()

    qs_reply = format_execution_reply(
        "quick_settings",
        "android",
        {"status": "ok", "completed_steps": [{"result": {"status": "ok", "data": {"status_text": "opened panel", "setting": "wifi"}}}]},
    )
    assert "Opened wifi panel" in qs_reply
