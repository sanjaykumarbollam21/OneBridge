import pytest
from starlette.testclient import TestClient

from hub.agent import (
    agent_planner,
    classify_skill_risk,
    execution_trace_store,
    redact_trace_params,
    undo_registry,
)
from hub.db import Base, engine
from hub.main import app
from hub.router import command_router
from hub.skills import init_skills
from hub.skills.base import skill_registry


@pytest.fixture(autouse=True)
def setup_clean_agent_env():
    Base.metadata.drop_all(bind=engine)
    Base.metadata.create_all(bind=engine)
    init_skills()
    execution_trace_store.clear()
    yield
    execution_trace_store.clear()
    Base.metadata.drop_all(bind=engine)


@pytest.fixture
def client():
    with TestClient(app) as c:
        yield c


def _register_and_pair_devices(client: TestClient) -> tuple[dict, dict]:
    phone = client.post(
        "/register-first-device",
        json={
            "device_name": "Phone",
            "platform": "android",
            "capabilities": [
                "toggle_dnd",
                "toggle_flashlight",
                "quick_settings",
                "send_sms",
                "get_battery",
            ],
        },
    ).json()
    pair_res = client.post(
        "/pair/start",
        headers={"Authorization": f"Bearer {phone['token']}"},
    )
    pc = client.post(
        "/pair/complete",
        json={
            "code": pair_res.json()["code"],
            "device_name": "Laptop",
            "platform": "windows",
            "capabilities": ["set_volume", "lock_device", "open_app"],
        },
    ).json()
    return phone, pc


def test_risk_policy_3_tier_classification():
    for ro_skill in ("get_battery", "read_notifications", "find_file", "recall", "web_search"):
        assert classify_skill_risk(ro_skill) == "read_only"
    assert classify_skill_risk("pc_file_and_system", {"operation": "disk_usage"}) == "read_only"

    for rev_skill in ("set_volume", "toggle_dnd", "toggle_flashlight", "quick_settings", "media_control", "remember"):
        assert classify_skill_risk(rev_skill) == "reversible"
    assert classify_skill_risk("pc_file_and_system", {"operation": "minimize_window"}) == "reversible"

    for irrev_skill in ("send_sms", "send_whatsapp", "make_call", "lock_device", "clear_notifications"):
        assert classify_skill_risk(irrev_skill) == "irreversible"
    assert classify_skill_risk("pc_file_and_system", {"operation": "shutdown"}) == "irreversible"
    assert classify_skill_risk("pc_file_and_system", {"operation": "open_file", "path": "setup.exe"}) == "irreversible"


@pytest.mark.asyncio
async def test_multi_step_planner_over_skill_registry_and_confirm_preservation():
    plan = await agent_planner.plan_from_text(
        "turn on wifi and then set volume to 50 and then lock my pc",
        sender_platform="android",
    )
    assert len(plan.steps) == 3
    assert [s.intent.skill.name for s in plan.steps] == [
        "quick_settings",
        "set_volume",
        "lock_device",
    ]
    assert [s.risk_tier for s in plan.steps] == [
        "reversible",
        "reversible",
        "irreversible",
    ]
    assert plan.highest_risk == "irreversible"
    assert plan.requires_confirmation is True
    assert plan.confirmation_step_indices == [3]
    assert plan.steps[0].undoable_expected is True
    assert plan.steps[2].undoable_expected is False

    # Quoted message containing 'then' must not be split into multiple steps
    wa_plan = await agent_planner.plan_from_text(
        "send whatsapp to Alice saying reach home then call me",
        sender_platform="windows",
    )
    assert len(wa_plan.steps) == 1
    assert wa_plan.steps[0].intent.skill.name == "send_whatsapp"
    assert wa_plan.requires_confirmation is True


def test_execution_trace_pii_redaction_and_user_isolation():
    redacted = redact_trace_params({
        "recipient": "Alice",
        "number": "+919876543210",
        "text": "My OTP is 482910",
        "query": "card 4111-1111-1111-1111 and key AIzaSyD1234567890abcdefghijk",
        "level": 60,
    })
    assert redacted["number"] == "[REDACTED_PHONE]"
    assert redacted["text"] == "[REDACTED_CONTENT]"
    assert redacted["recipient"] == "[REDACTED_CONTENT]"
    assert "4111-1111-1111-1111" not in redacted["query"]
    assert "AIzaSyD1234567890abcdefghijk" not in redacted["query"]
    assert redacted["level"] == 60

    trace = execution_trace_store.create_trace(
        user_id="user-a",
        goal="send sms to +919876543210 otp 482910",
        highest_risk="irreversible",
    )
    assert "+919876543210" not in trace.goal_redacted
    assert "482910" not in trace.goal_redacted
    assert execution_trace_store.get_trace(trace.trace_id, "user-a") is not None
    assert execution_trace_store.get_trace(trace.trace_id, "user-b") is None


def test_undo_hook_interface_for_reversible_vs_nonreversible():
    dnd_undo = undo_registry.build_undo_action("toggle_dnd", "android", {"state": "on"})
    assert dnd_undo is not None
    assert dnd_undo.skill_name == "toggle_dnd"
    assert dnd_undo.params == {"state": "off"}

    vol_undo = undo_registry.build_undo_action(
        "set_volume",
        "windows",
        {"level": 80},
        result={"status": "ok", "data": {"previous_level": 35}},
    )
    assert vol_undo is not None
    assert vol_undo.params == {"level": 35}

    # Read-only and irreversible skills must never return an undo action
    assert undo_registry.build_undo_action("get_battery", "android", {}) is None
    assert undo_registry.build_undo_action("send_sms", "android", {"number": "+919876543210", "text": "hi"}) is None
    assert undo_registry.build_undo_action("lock_device", "windows", {}) is None


def test_mid_plan_confirmation_and_undo_e2e(client: TestClient):
    phone, pc = _register_and_pair_devices(client)
    phone_headers = {"Authorization": f"Bearer {phone['token']}"}

    tkt_phone = client.post("/auth/ticket", headers=phone_headers).json()["ticket"]
    tkt_pc = client.post("/auth/ticket", headers={"Authorization": f"Bearer {pc['token']}"}).json()["ticket"]

    # Mock WS execution replies on PC so Hub dispatches end-to-end safely
    async def fake_execute(user_id, sender_device_id, target, action, params, command_id=None, timeout=10.0):
        dispatched.append((target, action, dict(params)))
        return {"command_id": "mock-cmd", "status": "ok", "outcome": "done", "data": {"status": "done"}}

    dispatched: list[tuple[str, str, dict]] = []
    orig_exec = command_router.execute_intent
    command_router.execute_intent = fake_execute
    try:
        with client.websocket_connect(f"/ws?ticket={tkt_phone}&protocol_version=2.0"), \
             client.websocket_connect(f"/ws?ticket={tkt_pc}&protocol_version=2.0"):

            # 1. Multi-step: reversible step 1 runs, irreversible step 2 pauses for confirmation
            res1 = client.post(
                "/command/text",
                headers=phone_headers,
                json={"text": "set volume to 45 and then lock my pc"},
            )
            assert res1.status_code == 200
            body1 = res1.json()
            assert body1["status"] == "confirm_required"
            assert body1["intent"]["skill"] == "lock_device"
            assert body1["confirmation_level"] == "hard"
            assert len(dispatched) == 1
            assert dispatched[0] == ("android", "volume", {"level": 45})

            # Confirm step 2 -> now lock_device executes
            res_conf = client.post(
                "/command/confirm",
                headers=phone_headers,
                json={"confirmation_id": body1["confirmation_id"]},
            )
            assert res_conf.status_code == 200
            assert res_conf.json()["status"] == "executed"
            assert dispatched[1] == ("windows", "lock", {})

            # 2. Reversible step with undo -> inspect redacted trace & trigger undo endpoint
            res2 = client.post(
                "/command/text",
                headers=phone_headers,
                json={"text": "turn on do not disturb"},
            )
            assert res2.status_code == 200
            body2 = res2.json()
            assert body2["status"] == "executed"
            trace_id = body2["result"]["trace_id"]
            assert body2["result"]["undoable_steps"][0]["skill"] == "toggle_dnd"

            # Unauthenticated access to trace / undo must be rejected
            assert client.get(f"/command/traces/{trace_id}").status_code in (401, 403)
            assert client.post(f"/command/undo/{trace_id}").status_code in (401, 403)

            trace_res = client.get(f"/command/traces/{trace_id}", headers=phone_headers)
            assert trace_res.status_code == 200
            assert trace_res.json()["steps"][0]["undoable"] is True

            undo_res = client.post(f"/command/undo/{trace_id}", headers=phone_headers)
            assert undo_res.status_code == 200
            undo_body = undo_res.json()
            assert undo_body["status"] == "ok"
            assert undo_body["undone_steps"][0]["skill"] == "toggle_dnd"
            assert dispatched[-1] == ("android", "toggle_dnd", {"state": "off"})

            # Trace shows undone=True and second undo reports nothing_to_undo
            trace_after = client.get(f"/command/traces/{trace_id}", headers=phone_headers).json()
            assert trace_after["status"] == "undone"
            assert trace_after["steps"][0]["undone"] is True
            undo_again = client.post(f"/command/undo/{trace_id}", headers=phone_headers)
            assert undo_again.json()["status"] == "nothing_to_undo"
    finally:
        command_router.execute_intent = orig_exec
        # Verify skill registry wasn't mutated
        assert skill_registry.get("lock_device") is not None
