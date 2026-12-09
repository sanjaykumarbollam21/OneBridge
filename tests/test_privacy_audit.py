import ast
import logging
import os

from starlette.testclient import TestClient

from hub.db import Base, engine
from hub.main import app
from hub.notifications.filters import notification_filter
from hub.security.audit import audit_logger
from hub.skills import init_skills
from hub.skills.sms import sms_rate_limiter

SENSITIVE_ARG_NAMES = {
    "text",
    "body",
    "message",
    "reply_text",
    "sms_text",
    "phone_number",
    "raw_number",
    "number",
    "otp",
    "title",
    "caller_name",
    "contact_name",
    "payload_text",
    "raw_text",
}

LOGGER_METHODS = {"debug", "info", "warning", "error", "exception", "critical"}


def _collect_hub_py_files() -> list[str]:
    hub_dir = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "hub"))
    files = []
    for root, _, filenames in os.walk(hub_dir):
        for fn in filenames:
            if fn.endswith(".py"):
                files.append(os.path.join(root, fn))
    return files


def _expr_contains_sensitive_name(node: ast.AST) -> str | None:
    if (
        isinstance(node, ast.Call)
        and isinstance(node.func, ast.Name)
        and node.func.id == "len"
    ):
        return None
    for child in ast.iter_child_nodes(node):
        bad = _expr_contains_sensitive_name(child)
        if bad:
            return bad
    if isinstance(node, ast.Name) and node.id in SENSITIVE_ARG_NAMES:
        return node.id
    if isinstance(node, ast.Attribute) and node.attr in SENSITIVE_ARG_NAMES:
        return node.attr
    return None


def test_ast_privacy_audit_no_sensitive_logger_formatting():
    violations = []
    for path in _collect_hub_py_files():
        with open(path, encoding="utf-8") as f:
            tree = ast.parse(f.read(), filename=path)
        for node in ast.walk(tree):
            if (
                isinstance(node, ast.Call)
                and isinstance(node.func, ast.Attribute)
                and node.func.attr in LOGGER_METHODS
            ):
                target_name = getattr(node.func.value, "id", "")
                if "log" in target_name.lower():
                    for arg in node.args:
                        bad = _expr_contains_sensitive_name(arg)
                        if bad:
                            violations.append(f"{os.path.relpath(path)}:{node.lineno} logs sensitive var '{bad}'")
    assert violations == [], f"Privacy audit AST violations: {violations}"


def test_e2e_canary_leak_audit(caplog):
    Base.metadata.drop_all(bind=engine)
    Base.metadata.create_all(bind=engine)
    init_skills()
    sms_rate_limiter.reset()
    audit_logger.clear()

    canary_phone = "+919876509876"
    canary_msg = "CANARY_SECRET_SMS_BODY_9911"
    canary_notif = "CANARY_SECRET_NOTIF_TEXT_7722"

    with caplog.at_level(logging.DEBUG):
        with TestClient(app) as client:
            phone = client.post(
                "/register-first-device",
                json={"device_name": "Phone", "platform": "android", "capabilities": ["send_sms"]},
            ).json()
            headers = {"Authorization": f"Bearer {phone['token']}"}
            notification_filter.allow_package(phone["user_id"], "com.whatsapp")

            tkt = client.post("/auth/ticket", headers=headers).json()["ticket"]
            with client.websocket_connect(f"/ws?ticket={tkt}") as ws:
                assert ws.receive_json()["type"] == "devices"
                ws.send_json({
                    "type": "notification_posted",
                    "id": "canary-n1",
                    "package_name": "com.whatsapp",
                    "app_name": "WhatsApp",
                    "title": "SecretSender",
                    "body": canary_notif,
                    "can_reply": True,
                })
                ws.send_json({
                    "type": "call_state",
                    "call_id": "canary-c1",
                    "state": "ringing",
                    "contact_name": "CanaryContact",
                    "phone_number": canary_phone,
                })

            sms_rate_limiter.record_sent(phone["user_id"], canary_phone)
            metrics_text = client.get("/metrics").text

    # Assert zero canary markers in logs, metrics, or audit log
    full_logs = caplog.text
    assert canary_phone not in full_logs
    assert canary_msg not in full_logs
    assert canary_notif not in full_logs
    assert canary_phone not in metrics_text
    assert canary_msg not in metrics_text
    assert canary_notif not in metrics_text

    for evt in audit_logger.get_events():
        serialized = str(evt)
        assert canary_phone not in serialized
        assert canary_msg not in serialized
        assert canary_notif not in serialized

    Base.metadata.drop_all(bind=engine)


def test_llm_fallback_does_not_log_raw_text(caplog):
    import asyncio

    from hub.intent.resolver import intent_resolver
    from hub.llm import MockLLMProvider, llm_orchestrator

    init_skills()
    mock = MockLLMProvider()
    mock.set_response({"skill": "web_search", "params": {"query": "weather"}, "target": "self", "confidence": 0.9})
    llm_orchestrator.mock_provider = mock
    canary_utterance = "CANARY_RAW_UTTERANCE_BODY_8844"

    with caplog.at_level(logging.DEBUG):
        asyncio.run(intent_resolver.resolve(f"can you somehow check {canary_utterance}", sender_platform="windows"))

    llm_orchestrator.mock_provider = None
    assert canary_utterance not in caplog.text
