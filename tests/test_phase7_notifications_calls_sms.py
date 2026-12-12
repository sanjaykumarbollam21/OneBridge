import pytest
from starlette.testclient import TestClient

from hub.calls.relay import call_relay
from hub.confirm import generate_prompt_for_intent
from hub.db import Base, engine
from hub.intent.resolver import ResolvedIntent, intent_resolver
from hub.main import app
from hub.notifications.filters import notification_filter
from hub.notifications.store import notification_store
from hub.skills import init_skills
from hub.skills.base import skill_registry
from hub.skills.sms import (
    format_last4,
    is_blocked_short_code,
    normalize_e164,
    sms_rate_limiter,
)


@pytest.fixture(autouse=True)
def setup_phase7_env():
    Base.metadata.drop_all(bind=engine)
    Base.metadata.create_all(bind=engine)
    init_skills()
    sms_rate_limiter.reset()
    yield
    sms_rate_limiter.reset()
    Base.metadata.drop_all(bind=engine)


@pytest.fixture
def client():
    with TestClient(app) as c:
        yield c


def register_phone_and_pc(client):
    phone = client.post(
        "/register-first-device",
        json={
            "device_name": "Pixel",
            "platform": "android",
            "capabilities": [
                "send_sms",
                "answer_call",
                "reject_call",
                "reply_to_notification",
                "dismiss_notification",
                "clear_notifications",
            ],
        },
    ).json()
    code = client.post(
        "/pair/start",
        headers={"Authorization": f"Bearer {phone['token']}"},
    ).json()["code"]
    pc = client.post(
        "/pair/complete",
        json={
            "code": code,
            "device_name": "Workstation",
            "platform": "windows",
            "capabilities": ["lock", "read_notifications"],
        },
    ).json()
    return phone, pc


def test_notification_filter_default_deny_hard_block_and_otp():
    uid = "user-notif-filter"
    notification_filter.clear_user(uid)

    # Default deny
    ok, reason = notification_filter.should_mirror(uid, "com.whatsapp", "Mom", "Hi!")
    assert ok is False
    assert reason == "not_allowlisted"

    # Hard-blocked banking & authenticator apps cannot even be added
    assert notification_filter.allow_package(uid, "com.google.android.apps.authenticator2") is False
    assert notification_filter.allow_package(uid, "com.sbi.lotusintouch") is False
    ok, reason = notification_filter.should_mirror(uid, "com.sbi.lotusintouch", "Alert", "Debited")
    assert ok is False
    assert reason == "blocked_app"

    # Allow WhatsApp
    assert notification_filter.allow_package(uid, "com.whatsapp") is True
    ok, reason = notification_filter.should_mirror(uid, "com.whatsapp", "Mom", "Dinner at 8?")
    assert ok is True
    assert reason == "ok"

    # OTP filtering
    ok_otp, reason_otp = notification_filter.should_mirror(
        uid,
        "com.whatsapp",
        "Bank Alert",
        "Your OTP is 482910. Do not share this code.",
    )
    assert ok_otp is False
    assert reason_otp == "otp"


def test_sms_e164_masking_short_codes_and_rate_limits():
    assert format_last4("+919876543210") == "3210"
    assert format_last4("12") == "12"
    assert normalize_e164("9876543210") == "+919876543210"
    assert normalize_e164("09876543210") == "+919876543210"
    assert normalize_e164("+14155551234") == "+14155551234"

    assert is_blocked_short_code("1800123456") is True
    assert is_blocked_short_code("1909") is True
    assert is_blocked_short_code("*123#") is True
    assert is_blocked_short_code("9876543210") is False

    # First time recipient -> hard confirmation; repeat -> soft confirmation
    skill = skill_registry.get("send_sms")
    assert skill.get_confirmation_level({"_user_id": "u1", "number": "+919876543210", "text": "Hi"}) == "hard"
    sms_rate_limiter.record_sent("u1", "+919876543210")
    assert skill.get_confirmation_level({"_user_id": "u1", "number": "+919876543210", "text": "Hi again"}) == "soft"

    # Number masking in confirmation prompt
    intent = ResolvedIntent(
        skill=skill,
        params={"recipient": "Mom", "recipient_label": "Mom", "number": "+919876543210", "text": "On my way"},
        target_platform="android",
        target_device="android",
        confidence=0.95,
        requires_confirmation=True,
        confirmation_level="hard",
    )
    prompt = generate_prompt_for_intent(intent)
    assert "3210" in prompt
    assert "987654" not in prompt

    # Enforce 5/hour rate limit
    for _ in range(4):
        ok, err = sms_rate_limiter.check_allowed("u1", "+919876543210")
        assert ok is True
        sms_rate_limiter.record_sent("u1", "+919876543210")

    ok_6th, err_6th = sms_rate_limiter.check_allowed("u1", "+919876543210")
    assert ok_6th is False
    assert "Hourly SMS limit" in err_6th


def test_notification_mirroring_call_relay_and_metrics_e2e(client):
    phone, pc = register_phone_and_pc(client)
    phone_headers = {"Authorization": f"Bearer {phone['token']}"}
    pc_headers = {"Authorization": f"Bearer {pc['token']}"}

    # Configure allowlist via REST
    res_allow = client.put(
        "/notifications/allowlist",
        headers=phone_headers,
        json={"packages": ["com.whatsapp", "com.sbi.lotusintouch"]},
    )
    assert res_allow.status_code == 200
    assert res_allow.json()["packages"] == ["com.whatsapp"]

    tkt_phone = client.post("/auth/ticket", headers=phone_headers).json()["ticket"]
    tkt_pc = client.post("/auth/ticket", headers=pc_headers).json()["ticket"]

    with client.websocket_connect(f"/ws?ticket={tkt_phone}") as ws_phone:
        assert ws_phone.receive_json()["type"] == "devices"
        with client.websocket_connect(f"/ws?ticket={tkt_pc}") as ws_pc:
            assert ws_pc.receive_json()["type"] == "devices"
            assert ws_phone.receive_json()["type"] == "devices"

            # 1. Phone posts allowed notification -> mirrored to PC
            ws_phone.send_json({
                "type": "notification_posted",
                "id": "notif-1",
                "package_name": "com.whatsapp",
                "app_name": "WhatsApp",
                "title": "Mom",
                "body": "Are you home yet?",
                "can_reply": True,
            })
            mirrored = ws_pc.receive_json()
            assert mirrored["type"] == "notification_mirror"
            assert mirrored["notification"]["id"] == "notif-1"
            assert mirrored["notification"]["can_reply"] is True

            # 2. Phone posts OTP notification -> filtered out, never reaches PC
            ws_phone.send_json({
                "type": "notification_posted",
                "id": "notif-otp",
                "package_name": "com.whatsapp",
                "app_name": "WhatsApp",
                "title": "Verify",
                "body": "Your OTP is 654321",
                "can_reply": False,
            })

            # 3. PC sends inline reply via REST -> Phone receives notification_action
            reply_res = client.post(
                "/notifications/notif-1/action",
                headers=pc_headers,
                json={"action": "reply", "reply_text": "On my way!"},
            )
            assert reply_res.status_code == 200
            phone_act = ws_phone.receive_json()
            assert phone_act["type"] == "notification_action"
            assert phone_act["notification_id"] == "notif-1"
            assert phone_act["reply_text"] == "On my way!"

            # 4. Phone posts incoming call -> PC receives call_state with masked last4
            ws_phone.send_json({
                "type": "call_state",
                "call_id": "call-99",
                "state": "ringing",
                "contact_name": "Mom",
                "phone_number": "+919876543210",
            })
            call_msg = ws_pc.receive_json()
            assert call_msg["type"] == "call_state"
            assert call_msg["state"] == "ringing"
            assert "3210" in call_msg["caller_display"]
            assert "987654" not in call_msg["caller_display"]

            # 5. PC answers call via REST -> Phone receives call_action
            ans_res = client.post("/calls/answer?call_id=call-99", headers=pc_headers)
            assert ans_res.status_code == 200
            phone_call_act = ws_phone.receive_json()
            assert phone_call_act["type"] == "call_action"
            assert phone_call_act["action"] == "answer_call"

            # 6. Call ends -> subsequent answer returns CALL_ENDED
            ws_phone.send_json({"type": "call_state", "call_id": "call-99", "state": "ended"})
            ended_msg = ws_pc.receive_json()
            assert ended_msg["type"] == "call_state"
            assert ended_msg["state"] == "ended"
            late_res = client.post("/calls/answer?call_id=call-99", headers=pc_headers)
            assert late_res.status_code == 409
            assert late_res.json()["detail"] == "CALL_ENDED"

    # Verify Prometheus metrics
    metrics_res = client.get("/metrics")
    assert metrics_res.status_code == 200
    body = metrics_res.text
    assert "notifications_relayed_total 1" in body
    assert 'notifications_filtered_total{reason="otp"} 1' in body
    assert 'notification_actions_total{status="ok"} 1' in body
    assert 'call_actions_total{status="ok"} 1' in body
    assert 'call_actions_total{status="ended"} 1' in body


@pytest.mark.asyncio
async def test_phase7_intent_resolution():
    intents = await intent_resolver.resolve(
        "send sms to Mom saying Dinner ready",
        sender_platform="windows",
        user_id="u-sms-intent",
    )
    assert len(intents) == 1
    assert intents[0].skill.name == "send_sms"
    assert intents[0].params["recipient"] == "Mom"
    assert intents[0].params["text"] == "Dinner ready"
    assert intents[0].confirmation_level == "hard"

    call_intents = await intent_resolver.resolve("answer the call", sender_platform="windows")
    assert len(call_intents) == 1
    assert call_intents[0].skill.name == "answer_call"
    assert call_intents[0].confirmation_level == "soft"

    notif_intents = await intent_resolver.resolve("clear all notifications", sender_platform="windows")
    assert len(notif_intents) == 1
    assert notif_intents[0].skill.name == "clear_notifications"
    assert notification_store.list_for_user("nonexistent") == []
    assert call_relay.get_active_call("nonexistent") is None


@pytest.mark.asyncio
async def test_read_notifications_and_allowlist_persistence(client):
    from hub.notifications.filters import NotificationFilter
    from hub.notifications.models import NotificationItem
    from hub.router import command_router

    phone, _ = register_phone_and_pc(client)
    uid = phone["user_id"]

    # Allowlist persists to DB across NotificationFilter instances
    client.put(
        "/notifications/allowlist",
        headers={"Authorization": f"Bearer {phone['token']}"},
        json={"packages": ["com.whatsapp"]},
    )
    fresh_filter = NotificationFilter()
    assert fresh_filter.get_allowlist(uid) == ["com.whatsapp"]

    # read_notifications summarizes stored notifications on Hub
    notification_store.add(
        uid,
        NotificationItem(
            id="n-read-1",
            user_id=uid,
            device_id=phone["device_id"],
            package_name="com.whatsapp",
            app_name="WhatsApp",
            title="Mom",
            body="Dinner ready",
        ),
    )
    res = await command_router.execute_intent(
        user_id=uid,
        sender_device_id=phone["device_id"],
        target="self",
        action="read_notifications",
        params={"limit": 5},
    )
    assert res["status"] == "ok"
    assert res["data"]["count"] == 1
    assert "WhatsApp" in res["data"]["summary"]


@pytest.mark.asyncio
async def test_outgoing_call_direction_preserved_and_cleared_on_end():
    call_relay._active_calls.clear()
    rec = await call_relay.handle_call_state(
        user_id="user-out-1",
        source_device_id="phone-1",
        payload={"call_id": "call-out-1", "state": "active", "contact_name": "Alex", "phone_number": "+919876500001"},
    )
    assert rec.state == "active"
    assert rec.direction == "outgoing"
    assert call_relay.get_active_call("user-out-1").direction == "outgoing"

    end_rec = await call_relay.handle_call_state(
        user_id="user-out-1",
        source_device_id="phone-1",
        payload={"call_id": "call-out-1", "state": "ended", "direction": "outgoing"},
    )
    assert end_rec.direction == "outgoing"
    assert call_relay.get_active_call("user-out-1") is None
