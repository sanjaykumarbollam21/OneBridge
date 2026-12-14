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
async def test_make_call_emergency_forces_dialer_only_and_whatsapp_reply_wording():
    import asyncio
    from unittest.mock import AsyncMock

    from hub.registry import registry
    from hub.router import command_router
    from hub.schemas import WSResultMessage
    from hub.skills.calls import (
        EMERGENCY_NUMBERS,
        is_emergency_number,
        normalize_call_number,
    )
    from hub.voice.ws_voice import format_execution_reply

    # Check required emergency numbers and +91 / trunk prefix variants
    for num in ("112", "911", "100", "101", "102", "108", "999"):
        assert num in EMERGENCY_NUMBERS
        assert is_emergency_number(num)
        assert is_emergency_number(f"+91 {num}")
        assert is_emergency_number(f"+91-{num}")
        assert normalize_call_number(f"+91{num}") == num

    assert is_emergency_number("0112")
    assert normalize_call_number("0112") == "112"
    assert not is_emergency_number("+91 9876543210")
    assert not is_emergency_number("Mom")

    # Register fake online Android device and verify router forces dial_only=True
    mock_ws = AsyncMock()
    sent_payloads = []

    async def fake_send(payload):
        sent_payloads.append(payload)
        if payload.get("type") == "execute":
            asyncio.get_running_loop().call_soon(
                lambda: asyncio.create_task(
                    command_router.handle_result(
                        WSResultMessage(
                            command_id=payload["command_id"],
                            status="ok",
                            data={"status": "opened_ui", "dialer_only": True},
                        )
                    )
                )
            )

    mock_ws.send_json = fake_send
    await registry.register("phone-1", "u-emerg", "Pixel", "android", ["make_call"], mock_ws)
    try:
        res = await command_router.execute_intent(
            user_id="u-emerg",
            sender_device_id="dev-1",
            target="android",
            action="make_call",
            params={"recipient": "+91-112", "number": "+91-112"},
        )
        assert res["status"] == "ok"
        assert res["data"]["dialer_only"] is True
        exec_msg = sent_payloads[-1]
        assert exec_msg["params"]["number"] == "112"
        assert exec_msg["params"]["dial_only"] is True
        assert exec_msg["params"]["action_mode"] == "open_dialer_only"

        dial_reply = format_execution_reply(
            "make_call",
            "android",
            {"status": "ok", "completed_steps": [{"result": res}]},
            confirmed=True,
        )
        assert dial_reply == "Opened the dialer. Tap call to confirm."
    finally:
        await registry.unregister("phone-1")

    wa_reply = format_execution_reply(
        "send_whatsapp",
        "android",
        {"status": "ok", "outcome": "opened_ui", "completed_steps": [{"result": {"status": "ok", "outcome": "opened_ui", "data": {"opened_whatsapp": True, "status": "opened_ui"}}}]},
        confirmed=True,
    )
    assert wa_reply == "Message is ready, tap send."

    wa_missing_reply = format_execution_reply(
        "send_whatsapp",
        "android",
        {
            "status": "failed",
            "outcome": "unsupported",
            "error": "WhatsApp is not installed",
            "completed_steps": [{"result": {"status": "error", "outcome": "unsupported", "error": "WhatsApp is not installed", "data": {"status": "unsupported", "whatsapp_installed": False, "missing": "WhatsApp"}}}],
        },
        confirmed=True,
    )
    assert "WhatsApp is not installed" in wa_missing_reply

    qs_wifi = format_execution_reply(
        "quick_settings",
        "android",
        {"status": "ok", "completed_steps": [{"result": {"status": "ok", "outcome": "opened_ui", "data": {"status": "opened_ui", "status_text": "opened panel", "setting": "wifi"}}}]},
    )
    assert qs_wifi == "Opened the Wi-Fi panel, tap to switch."

    qs_bt = format_execution_reply(
        "quick_settings",
        "android",
        {"status": "ok", "completed_steps": [{"result": {"status": "ok", "outcome": "opened_ui", "data": {"status": "opened_ui", "status_text": "opened panel", "setting": "bluetooth"}}}]},
    )
    assert qs_bt == "Opened the Bluetooth panel, tap to switch."

    qs_data = format_execution_reply(
        "quick_settings",
        "android",
        {"status": "ok", "completed_steps": [{"result": {"status": "ok", "outcome": "opened_ui", "data": {"status": "opened_ui", "status_text": "opened panel", "setting": "mobile_data"}}}]},
    )
    assert qs_data == "Opened the Mobile Data panel, tap to switch."

    bright_done = format_execution_reply(
        "quick_settings",
        "android",
        {"status": "ok", "completed_steps": [{"result": {"status": "ok", "outcome": "done", "data": {"status": "done", "setting": "brightness", "value": 80}}}]},
    )
    assert bright_done == "Brightness updated."

    perm_reply = format_execution_reply(
        "quick_settings",
        "android",
        {"status": "failed", "outcome": "permission_missing", "completed_steps": [{"result": {"status": "error", "outcome": "permission_missing", "error": "WRITE_SETTINGS permission missing", "data": {"status": "permission_missing", "missing": "WRITE_SETTINGS"}}}]},
    )
    assert "WRITE_SETTINGS" in perm_reply

    unsup_reply = format_execution_reply(
        "toggle_dnd",
        "windows",
        {"status": "failed", "outcome": "unsupported", "completed_steps": [{"result": {"status": "error", "outcome": "unsupported", "error": "Focus Assist unavailable", "data": {"status": "unsupported", "missing": "Focus Assist"}}}]},
    )
    assert "Focus Assist" in unsup_reply

    failed_reply = format_execution_reply(
        "set_timer",
        "android",
        {"status": "failed", "outcome": "failed", "error": "timeout"},
    )
    assert "timeout" in failed_reply

    done_reply = format_execution_reply(
        "set_volume",
        "android",
        {"status": "ok", "completed_steps": [{"result": {"status": "ok", "outcome": "done", "data": {"status": "done", "volume_set": True}}}]},
        confirmed=True,
    )
    assert "executed successfully" not in done_reply.lower()
    assert done_reply == "Done."

    open_app_reply = format_execution_reply(
        "open_app",
        "android",
        {"status": "ok", "completed_steps": [{"result": {"status": "ok", "outcome": "done", "data": {"status": "done", "opened_app": True, "app_name": "WhatsApp"}}}]},
    )
    assert open_app_reply == "Opening WhatsApp."


@pytest.mark.asyncio
async def test_get_battery_skill_patterns_telemetry_and_reply():
    from unittest.mock import AsyncMock

    from hub.registry import DeviceRegistry
    from hub.voice.ws_voice import format_execution_reply

    bat_skill = skill_registry.get("get_battery")
    assert bat_skill is not None
    assert bat_skill.default_target == "phone"
    assert bat_skill.confirmation == "none"
    assert bat_skill.supported_platforms == ["android"]

    for phrase in (
        "phone battery",
        "check my phone battery",
        "what is my phone battery percentage",
        "phone ki battery kitni hai",
        "phone battery entha",
        "get battery",
    ):
        matched = match_rules(phrase)
        assert matched is not None, f"Expected match for {phrase}"
        assert matched.skill_name == "get_battery"

    # Existing PC battery pattern remains intact
    pc_bat = match_rules("check battery status")
    assert pc_bat is not None
    assert pc_bat.skill_name == "pc_file_and_system"
    assert pc_bat.params.get("operation") == "battery_status"

    resolved = await intent_resolver.resolve("phone battery", sender_platform="windows")
    assert len(resolved) == 1
    assert resolved[0].skill.name == "get_battery"
    assert resolved[0].target_platform == "android"

    reply = format_execution_reply(
        "get_battery",
        "phone",
        {
            "status": "ok",
            "completed_steps": [
                {
                    "result": {
                        "status": "ok",
                        "outcome": "done",
                        "data": {"status": "done", "battery_pct": 82, "charging": True, "wifi_connected": True},
                    }
                }
            ],
        },
    )
    assert reply == "Phone battery is 82% and charging on Wi-Fi."

    unavailable = format_execution_reply(
        "get_battery",
        "phone",
        {"status": "ok", "completed_steps": [{"result": {"status": "ok", "data": {"battery_pct": None}}}]},
    )
    assert unavailable == "Phone battery is unavailable."

    # Registry telemetry update broadcasts live telemetry inside online devices payload
    reg = DeviceRegistry()
    ws_phone = AsyncMock()
    ws_pc = AsyncMock()
    await reg.register("dev-phone", "u1", "My Phone", "android", ["get_battery"], ws_phone)
    await reg.register("dev-pc", "u1", "My PC", "windows", ["lock_device"], ws_pc)
    ws_pc.send_json.reset_mock()

    await reg.update_telemetry(
        "dev-phone",
        {"battery_pct": 76, "charging": False, "wifi_connected": True},
        broadcast=True,
    )
    ws_pc.send_json.assert_awaited()
    payload = ws_pc.send_json.call_args.args[0]
    assert payload["type"] == "devices"
    phone_entry = next(d for d in payload["online"] if d["id"] == "dev-phone")
    assert phone_entry["telemetry"]["battery_pct"] == 76
    assert phone_entry["telemetry"]["wifi_connected"] is True


@pytest.mark.asyncio
async def test_safe_pc_window_control_skills_and_replies():
    from pydantic import ValidationError

    from hub.voice.ws_voice import format_execution_reply

    pc_skill = skill_registry.get("pc_file_and_system")
    assert pc_skill is not None

    window_ops = [
        ("show desktop", "show_desktop", "Showing desktop."),
        ("minimize all windows", "show_desktop", "Showing desktop."),
        ("minimize window", "minimize_window", "Window minimized."),
        ("maximize active window", "maximize_window", "Window maximized."),
        ("snap window left", "snap_left", "Snapped window left."),
        ("snap right", "snap_right", "Snapped window right."),
        ("sleep display", "sleep_display", "Display turned off."),
        ("monitor band karo", "sleep_display", "Display turned off."),
    ]
    for phrase, expected_op, expected_reply in window_ops:
        matched = match_rules(phrase)
        assert matched is not None, f"Failed to match '{phrase}'"
        assert matched.skill_name == "pc_file_and_system"
        assert matched.params.get("operation") == expected_op
        assert pc_skill.get_confirmation_level({"operation": expected_op}) == "none"

        resolved = await intent_resolver.resolve(phrase, sender_platform="android")
        assert len(resolved) == 1
        assert resolved[0].target_platform == "windows"
        assert resolved[0].confirmation_level == "none"

        reply = format_execution_reply(
            "pc_file_and_system",
            "pc",
            {
                "status": "ok",
                "completed_steps": [
                    {"result": {"status": "ok", "outcome": "done", "data": {"status": "done", "operation": expected_op}}}
                ],
            },
        )
        assert reply == expected_reply

    # Existing desktop folder pattern must stay intact
    folder_match = match_rules("open desktop folder")
    assert folder_match is not None
    assert folder_match.skill_name == "pc_file_and_system"
    assert folder_match.params == {"operation": "open_folder", "path": "desktop"}

    # Unrestricted mouse/keyboard operations must not validate
    with pytest.raises(ValidationError):
        pc_skill.parameters(operation="mouse_click")
    with pytest.raises(ValidationError):
        pc_skill.parameters(operation="type_text")


@pytest.mark.asyncio
async def test_slice1_open_app_phrasing_cleanup_and_targets():
    cases = [
        ("please open Google Chrome on my pc", {"app_name": "Google Chrome"}, "windows"),
        ("launch VS Code on laptop", {"app_name": "VS Code"}, "windows"),
        ("open Spotify app on my phone", {"app_name": "Spotify"}, "android"),
        ("kholo WhatsApp on phone", {"app_name": "WhatsApp"}, "android"),
        ("YouTube open cheyyi on mobile", {"app_name": "YouTube"}, "android"),
        ("can you run Calculator on pc", {"app_name": "Calculator"}, "windows"),
    ]
    for phrase, expected_params, expected_platform in cases:
        resolved = await intent_resolver.resolve(phrase, sender_platform="android")
        assert len(resolved) == 1, f"Expected single match for '{phrase}'"
        assert resolved[0].skill.name == "open_app"
        assert resolved[0].params == expected_params
        assert resolved[0].target_platform == expected_platform


@pytest.mark.asyncio
async def test_slice2_whatsapp_and_sms_messaging_flows_and_confirmations():
    from hub.dialog import dialog_manager
    from hub.voice.ws_voice import format_execution_reply

    cases = [
        ("please send whatsapp to Alice Smith saying reached safely", "send_whatsapp", {"recipient": "Alice Smith", "message": "reached safely"}),
        ("message Bob on whatsapp saying running late", "send_whatsapp", {"recipient": "Bob", "message": "running late"}),
        ("whatsapp Dr. Kumar that meeting starts at 5", "send_whatsapp", {"recipient": "Dr. Kumar", "message": "meeting starts at 5"}),
        ("Ravi Kumar ko whatsapp pe hello bhejo", "send_whatsapp", {"recipient": "Ravi Kumar", "message": "hello"}),
        ("text Alice Smith saying on my way", "send_sms", {"recipient": "Alice Smith", "text": "on my way"}),
        ("send a text message to +919876543210 saying otp test", "send_sms", {"recipient": "+919876543210", "text": "otp test"}),
    ]
    for phrase, expected_skill, expected_params in cases:
        resolved = await intent_resolver.resolve(phrase, sender_platform="windows")
        assert len(resolved) == 1, f"Failed for '{phrase}'"
        assert resolved[0].skill.name == expected_skill
        assert resolved[0].target_platform == "android"
        assert resolved[0].requires_confirmation is True
        for k, v in expected_params.items():
            assert resolved[0].params.get(k) == v

    # Slot-filling works for incomplete WhatsApp & SMS prompts too
    turn_wa = await dialog_manager.process_user_text(user_id="u-slice2", text="send whatsapp to Mom")
    assert turn_wa.type == "clarify"
    assert "message" in turn_wa.missing_slots

    sms_reply = format_execution_reply(
        "send_sms",
        "phone",
        {"status": "ok", "completed_steps": [{"result": {"status": "ok", "outcome": "done", "data": {"status": "done", "sms_dispatched": True}}}]},
        confirmed=True,
    )
    assert sms_reply == "SMS sent."


@pytest.mark.asyncio
async def test_slice3_files_search_open_file_and_safe_folder():
    from hub.voice.ws_voice import format_execution_reply

    pc_skill = skill_registry.get("pc_file_and_system")
    assert pc_skill is not None

    # Safe documents/PDF open_file uses none confirmation; executables require hard confirmation
    assert pc_skill.get_confirmation_level({"operation": "open_file", "path": "resume.pdf"}) == "none"
    assert pc_skill.get_confirmation_level({"operation": "open_file", "path": "setup.exe"}) == "hard"
    assert pc_skill.get_confirmation_level({"operation": "open_file", "path": "archive.zip"}) == "hard"

    m_open_file = await intent_resolver.resolve("open resume.pdf on my pc", sender_platform="android")
    assert len(m_open_file) == 1
    assert m_open_file[0].skill.name == "pc_file_and_system"
    assert m_open_file[0].params == {"operation": "open_file", "path": "resume.pdf"}
    assert m_open_file[0].target_platform == "windows"

    m_open_file2 = await intent_resolver.resolve("please open the file quarterly report on pc", sender_platform="android")
    assert len(m_open_file2) == 1
    assert m_open_file2[0].params == {"operation": "open_file", "path": "quarterly report"}

    # "open file explorer" must stay open_app, not open_file
    m_explorer = await intent_resolver.resolve("open file explorer on pc", sender_platform="android")
    assert len(m_explorer) == 1
    assert m_explorer[0].skill.name == "open_app"
    assert m_explorer[0].params == {"app_name": "file explorer"}

    m_folder = await intent_resolver.resolve("show my documents folder", sender_platform="android")
    assert len(m_folder) == 1
    assert m_folder[0].skill.name == "pc_file_and_system"
    assert m_folder[0].params == {"operation": "open_folder", "path": "documents"}

    m_find = await intent_resolver.resolve("resume file khojo", sender_platform="windows")
    assert len(m_find) == 1
    assert m_find[0].skill.name == "find_file"
    assert m_find[0].params["query"] == "resume"

    assert format_execution_reply(
        "find_file",
        "pc",
        {"status": "ok", "completed_steps": [{"result": {"status": "ok", "data": {"matches": [{"name": "resume.pdf"}]}}}]},
    ) == "Found resume.pdf."
    assert format_execution_reply(
        "find_file",
        "pc",
        {"status": "ok", "completed_steps": [{"result": {"status": "ok", "data": {"matches": []}}}]},
    ) == "No matching files found."
    assert format_execution_reply(
        "pc_file_and_system",
        "pc",
        {"status": "ok", "completed_steps": [{"result": {"status": "ok", "outcome": "opened_ui", "data": {"operation": "open_file", "opened_file": "resume.pdf"}}}]},
    ) == "Opened resume.pdf."


@pytest.mark.asyncio
async def test_slice4_open_website_web_search_and_safety():
    from pydantic import ValidationError

    from hub.voice.ws_voice import format_execution_reply

    web_skill = skill_registry.get("open_website")
    assert web_skill is not None
    assert web_skill.confirmation == "none"

    site_m = await intent_resolver.resolve("open github.com on my pc", sender_platform="android")
    assert len(site_m) == 1
    assert site_m[0].skill.name == "open_website"
    assert web_skill.parameters(**site_m[0].params).url == "https://github.com"
    assert site_m[0].target_platform == "windows"

    site_m2 = await intent_resolver.resolve("visit website https://docs.python.org/3/", sender_platform="windows")
    assert len(site_m2) == 1
    assert site_m2[0].skill.name == "open_website"
    assert site_m2[0].params["url"] == "https://docs.python.org/3/"

    # Non-web schemes rejected by validator
    with pytest.raises(ValidationError):
        web_skill.parameters(url="javascript:alert(1)")
    with pytest.raises(ValidationError):
        web_skill.parameters(url="file:///C:/Windows/win.ini")

    # Improved web search phrasing
    yt_m = await intent_resolver.resolve("search on youtube for lofi beats on pc", sender_platform="android")
    assert len(yt_m) == 1
    assert yt_m[0].skill.name == "web_search"
    assert yt_m[0].params == {"engine": "youtube", "query": "lofi beats"}

    yt_m2 = await intent_resolver.resolve("youtube search FastAPI tutorial", sender_platform="windows")
    assert len(yt_m2) == 1
    assert yt_m2[0].skill.name == "web_search"
    assert yt_m2[0].params == {"engine": "youtube", "query": "FastAPI tutorial"}

    # Voice replies are specific instead of generic "Opened. Tap to finish."
    assert format_execution_reply(
        "open_website",
        "pc",
        {"status": "ok", "completed_steps": [{"result": {"status": "ok", "outcome": "opened_ui", "data": {"opened_website": True, "host": "github.com"}}}]},
    ) == "Opened github.com."
    assert format_execution_reply(
        "web_search",
        "pc",
        {"status": "ok", "completed_steps": [{"result": {"status": "ok", "outcome": "opened_ui", "data": {"url": "https://www.youtube.com/results?search_query=lofi", "engine": "youtube", "query": "lofi"}}}]},
    ) == "Searching Youtube for lofi."
