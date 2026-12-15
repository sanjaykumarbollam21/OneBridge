import pytest
from starlette.testclient import TestClient

from hub.db import Base, engine
from hub.main import app
from hub.mirror import screen_mirror_manager


@pytest.fixture(autouse=True)
def clean_mirror_env():
    Base.metadata.drop_all(bind=engine)
    Base.metadata.create_all(bind=engine)
    screen_mirror_manager.clear()
    yield
    screen_mirror_manager.clear()
    Base.metadata.drop_all(bind=engine)


@pytest.fixture
def client():
    with TestClient(app) as c:
        yield c


def _register_phone_and_pc(client: TestClient) -> tuple[dict, dict]:
    phone = client.post(
        "/register-first-device",
        json={"device_name": "Phone", "platform": "android", "capabilities": ["ping"]},
    ).json()
    pair = client.post(
        "/pair/start",
        headers={"Authorization": f"Bearer {phone['token']}"},
    ).json()
    pc = client.post(
        "/pair/complete",
        json={
            "code": pair["code"],
            "device_name": "Workstation",
            "platform": "windows",
            "capabilities": ["lock"],
        },
    ).json()
    return phone, pc


def _ticket(client: TestClient, token: str) -> str:
    return client.post("/auth/ticket", headers={"Authorization": f"Bearer {token}"}).json()["ticket"]


def test_screen_mirror_requires_per_session_consent_and_enforces_view_only(client: TestClient):
    phone, pc = _register_phone_and_pc(client)
    tkt_phone = _ticket(client, phone["token"])
    tkt_pc = _ticket(client, pc["token"])

    with client.websocket_connect(f"/ws?ticket={tkt_phone}&protocol_version=2.0") as ws_phone, \
         client.websocket_connect(f"/ws?ticket={tkt_pc}&protocol_version=2.0") as ws_pc:
        assert ws_phone.receive_json()["type"] == "devices"
        assert ws_pc.receive_json()["type"] == "devices"
        # Drain device update caused by PC connect
        assert ws_phone.receive_json()["type"] == "devices"

        # 1. PC requests view-only mirroring -> must stay pending_consent, phone gets prompt
        ws_pc.send_json({"type": "screen_mirror_request", "target_device_id": phone["device_id"]})
        pc_status = ws_pc.receive_json()
        phone_req = ws_phone.receive_json()

        assert pc_status["type"] == "screen_mirror_status"
        assert pc_status["status"] == "pending_consent"
        assert pc_status["view_only"] is True
        sid = pc_status["session_id"]

        assert phone_req["type"] == "screen_mirror_request"
        assert phone_req["session_id"] == sid
        assert phone_req["view_only"] is True

        # 2. Signaling before phone consent must be rejected
        ws_phone.send_json({"type": "screen_mirror_offer", "session_id": sid, "sdp": "v=0..."})
        pre_reject = ws_phone.receive_json()
        assert pre_reject["status"] == "rejected"
        assert "consent" in pre_reject["error"]

        # 3. PC cannot self-approve phone's consent
        ws_pc.send_json({"type": "screen_mirror_response", "session_id": sid, "accepted": True})
        spoof_reject = ws_pc.receive_json()
        assert spoof_reject["status"] == "rejected"

        # 4. Phone grants consent -> status becomes active for both
        ws_phone.send_json({"type": "screen_mirror_response", "session_id": sid, "accepted": True})
        phone_ack = ws_phone.receive_json()
        pc_ack = ws_pc.receive_json()
        assert phone_ack["status"] == "active"
        assert pc_ack["status"] == "active"

        # 5. Relay SDP offer, answer, and host ICE candidate (Hub relays signals only)
        ws_phone.send_json({"type": "screen_mirror_offer", "session_id": sid, "sdp": "v=0 offer-sdp"})
        offer_relayed = ws_pc.receive_json()
        assert offer_relayed["type"] == "screen_mirror_offer"
        assert offer_relayed["sdp"] == "v=0 offer-sdp"
        assert offer_relayed["view_only"] is True

        ws_pc.send_json({"type": "screen_mirror_answer", "session_id": sid, "sdp": "v=0 answer-sdp"})
        answer_relayed = ws_phone.receive_json()
        assert answer_relayed["type"] == "screen_mirror_answer"
        assert answer_relayed["sdp"] == "v=0 answer-sdp"

        ws_phone.send_json({
            "type": "screen_mirror_ice",
            "session_id": sid,
            "candidate": "candidate:1 1 udp 2122260223 192.168.1.20 55555 typ host",
            "sdpMid": "0",
            "sdpMLineIndex": 0,
        })
        ice_relayed = ws_pc.receive_json()
        assert ice_relayed["type"] == "screen_mirror_ice"
        assert "192.168.1.20" in ice_relayed["candidate"]

        # 6. Remote input / tap control must be rejected (view-only)
        ws_pc.send_json({"type": "screen_mirror_input", "session_id": sid, "x": 100, "y": 200})
        inp_reject = ws_pc.receive_json()
        assert inp_reject["status"] == "rejected"
        assert inp_reject["error"] == "view_only_enforced"

        # 7. Immediate stop from phone notifies PC right away
        ws_phone.send_json({"type": "screen_mirror_stop", "session_id": sid, "reason": "user_stopped"})
        phone_stop = ws_phone.receive_json()
        pc_stop = ws_pc.receive_json()
        assert phone_stop["type"] == "screen_mirror_stop"
        assert pc_stop["type"] == "screen_mirror_stop"
        assert pc_stop["reason"] == "user_stopped"


def test_screen_mirror_device_revocation_stops_session_immediately(client: TestClient):
    phone, pc = _register_phone_and_pc(client)
    tkt_phone = _ticket(client, phone["token"])
    tkt_pc = _ticket(client, pc["token"])

    with client.websocket_connect(f"/ws?ticket={tkt_phone}&protocol_version=2.0") as ws_phone, \
         client.websocket_connect(f"/ws?ticket={tkt_pc}&protocol_version=2.0") as ws_pc:
        assert ws_phone.receive_json()["type"] == "devices"
        assert ws_pc.receive_json()["type"] == "devices"
        assert ws_phone.receive_json()["type"] == "devices"

        ws_pc.send_json({"type": "screen_mirror_request", "target_device_id": phone["device_id"]})
        sid = ws_pc.receive_json()["session_id"]
        assert ws_phone.receive_json()["type"] == "screen_mirror_request"
        ws_phone.send_json({"type": "screen_mirror_response", "session_id": sid, "accepted": True})
        assert ws_phone.receive_json()["status"] == "active"
        assert ws_pc.receive_json()["status"] == "active"

        # Revoke PC -> phone receives immediate screen_mirror_stop
        rev_res = client.delete(
            f"/devices/{pc['device_id']}",
            headers={"Authorization": f"Bearer {phone['token']}"},
        )
        assert rev_res.status_code == 200
        stop_evt = ws_phone.receive_json()
        assert stop_evt["type"] == "screen_mirror_stop"
        assert stop_evt["session_id"] == sid
        assert stop_evt["reason"] == "revoked"
