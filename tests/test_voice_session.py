import numpy as np
import pytest
from starlette.testclient import TestClient
from starlette.websockets import WebSocketDisconnect

from hub.config import settings
from hub.db import Base, engine
from hub.main import app
from hub.skills import init_skills
from hub.voice.session import (
    classify_spoken_confirmation,
    is_stt_hallucination,
    strip_wake_phrase,
)
from hub.voice.stt import MockSTTProvider, stt_orchestrator
from hub.voice.tts import MockTTSProvider, tts_orchestrator


def generate_pcm_sine(freq=440.0, duration_sec=0.1, sample_rate=16000, amplitude=0.5) -> bytes:
    t = np.linspace(0, duration_sec, int(sample_rate * duration_sec), endpoint=False)
    samples = (amplitude * np.sin(2 * np.pi * freq * t) * 32767).astype(np.int16)
    return samples.tobytes()

@pytest.fixture(autouse=True)
def setup_env(monkeypatch):
    Base.metadata.drop_all(bind=engine)
    Base.metadata.create_all(bind=engine)
    init_skills()
    monkeypatch.setattr(settings, "HEARTBEAT_TIMEOUT_SECONDS", 3600.0)

    mock_stt = MockSTTProvider()
    mock_tts = MockTTSProvider()
    stt_orchestrator.mock_provider = mock_stt
    tts_orchestrator.mock_provider = mock_tts
    yield
    stt_orchestrator.mock_provider = None
    tts_orchestrator.mock_provider = None
    Base.metadata.drop_all(bind=engine)


@pytest.fixture
def client():
    with TestClient(app) as c:
        yield c

def register_user_phone_and_pc(client) -> tuple[dict, dict]:
    res_phone = client.post("/register-first-device", json={
        "device_name": "Pixel 8",
        "platform": "android",
        "capabilities": ["notify", "set_alarm", "flashlight", "send_message"]
    })
    phone = res_phone.json()

    res_pair = client.post("/pair/start", headers={"Authorization": f"Bearer {phone['token']}"})
    code = res_pair.json()["code"]

    res_pc = client.post("/pair/complete", json={
        "code": code,
        "device_name": "PC",
        "platform": "windows",
        "capabilities": ["lock", "volume", "open_app"]
    })
    pc = res_pc.json()
    return phone, pc

def test_classify_spoken_confirmation():
    assert classify_spoken_confirmation("yes") is True
    assert classify_spoken_confirmation("Yeah, go ahead") is True
    assert classify_spoken_confirmation("Confirm please") is True
    assert classify_spoken_confirmation("sure") is True

    assert classify_spoken_confirmation("no") is False
    assert classify_spoken_confirmation("cancel") is False
    assert classify_spoken_confirmation("stop that") is False
    assert classify_spoken_confirmation("nevermind") is False

    assert classify_spoken_confirmation("what time is it") is None
    assert classify_spoken_confirmation("maybe tomorrow") is None

    # Hinglish & Telugu/Tenglish confirmations
    assert classify_spoken_confirmation("haan karo") is True
    assert classify_spoken_confirmation("Theek hai") is True
    assert classify_spoken_confirmation("avunu chey") is True
    assert classify_spoken_confirmation("సరే") is True
    assert classify_spoken_confirmation("nahi mat karo") is False
    assert classify_spoken_confirmation("oddu") is False
    assert classify_spoken_confirmation("వద్దు") is False


def test_strip_wake_phrase_supports_onebridge_and_beru():
    assert strip_wake_phrase("Hey OneBridge, lock my PC") == "lock my PC"
    assert strip_wake_phrase("OneBridge! set volume to 40") == "set volume to 40"
    assert strip_wake_phrase("Hey Beru, set volume to 50 on my PC") == "set volume to 50 on my PC"
    assert strip_wake_phrase("beru turn on wifi") == "turn on wifi"

def get_ticket(client, device_token: str) -> str:
    res = client.post("/auth/ticket", headers={"Authorization": f"Bearer {device_token}"})
    assert res.status_code == 200
    return res.json()["ticket"]

def test_voice_ws_raw_token_rejected(client):
    phone, _ = register_user_phone_and_pc(client)
    with pytest.raises(WebSocketDisconnect) as exc:
        with client.websocket_connect(f"/voice?token={phone['token']}") as ws:  # noqa: F841
            pass
    assert exc.value.code == 1008

def test_voice_ws_invalid_ticket_rejected(client):
    with pytest.raises(WebSocketDisconnect) as exc:
        with client.websocket_connect("/voice?ticket=invalid_ticket") as ws:  # noqa: F841
            pass
    assert exc.value.code == 1008

def test_voice_ws_complete_turn_flow(client):
    phone, pc = register_user_phone_and_pc(client)
    stt_orchestrator.mock_provider.set_transcript("Hey Beru, set volume to 50 on my PC")

    # Connect PC to regular /ws so it can execute volume if targeted
    tkt_pc = get_ticket(client, pc['token'])
    with client.websocket_connect(f"/ws?ticket={tkt_pc}") as ws_pc:
        _ = ws_pc.receive_json()

        # Phone connects to /voice
        tkt_phone = get_ticket(client, phone['token'])
        with client.websocket_connect(f"/voice?ticket={tkt_phone}") as ws_voice:
            # 1. Start session
            ws_voice.send_json({"type": "voice_start", "mode": "wake_word", "tts": "client"})
            msg_listening = ws_voice.receive_json()
            assert msg_listening["type"] == "listening"

            # 2. Feed audio chunk and end session
            ws_voice.send_bytes(generate_pcm_sine(duration_sec=0.2))
            ws_voice.send_json({"type": "voice_end"})

            # 3. Receive thinking, final_transcript, and reply
            msg_thinking = ws_voice.receive_json()
            assert msg_thinking["type"] == "thinking"

            msg_transcript = ws_voice.receive_json()
            assert msg_transcript["type"] == "final_transcript"
            assert msg_transcript["text"] == "Hey Beru, set volume to 50 on my PC"

            # PC will receive execute for set_volume
            pc_exec = ws_pc.receive_json()
            assert pc_exec["type"] == "execute"
            assert pc_exec["action"] == "volume"
            assert pc_exec["params"]["level"] == 50

            # PC replies with ok result
            ws_pc.send_json({
                "type": "result",
                "command_id": pc_exec["command_id"],
                "status": "ok",
                "data": {"volume": 50}
            })

            # Voice client receives reply
            msg_reply = ws_voice.receive_json()
            assert msg_reply["type"] == "reply"
            assert msg_reply["speak"] is True
            assert "50%" in msg_reply["text"]

            msg_done = ws_voice.receive_json()
            assert msg_done["type"] == "done"

def test_voice_ws_spoken_confirmation_flow(client):
    phone, pc = register_user_phone_and_pc(client)

    tkt_pc = get_ticket(client, pc['token'])
    with client.websocket_connect(f"/ws?ticket={tkt_pc}") as ws_pc:
        _ = ws_pc.receive_json()

        tkt_phone = get_ticket(client, phone['token'])
        with client.websocket_connect(f"/voice?ticket={tkt_phone}") as ws_voice:
            # Turn 1: User says "lock my pc"
            stt_orchestrator.mock_provider.set_transcript("lock my pc")

            ws_voice.send_json({"type": "voice_start", "mode": "wake_word", "tts": "client"})
            _ = ws_voice.receive_json()  # listening

            ws_voice.send_bytes(generate_pcm_sine(duration_sec=0.2))
            ws_voice.send_json({"type": "voice_end"})

            _ = ws_voice.receive_json()  # thinking
            _ = ws_voice.receive_json()  # final_transcript

            # Hub replies with confirmation prompt and re-opens listening
            reply_conf = ws_voice.receive_json()
            assert reply_conf["type"] == "reply"
            assert reply_conf["expect_reply"] is True
            assert reply_conf["action"] == "confirm"
            assert "Lock windows screen" in reply_conf["text"]

            msg_listen_again = ws_voice.receive_json()
            assert msg_listen_again["type"] == "listening"

            # Turn 2: User says "yes" to confirm
            stt_orchestrator.mock_provider.set_transcript("yes please")
            ws_voice.send_bytes(generate_pcm_sine(duration_sec=0.2))
            ws_voice.send_json({"type": "voice_end"})

            _ = ws_voice.receive_json()  # thinking
            _ = ws_voice.receive_json()  # final_transcript

            # PC receives execute command for lock
            pc_exec = ws_pc.receive_json()
            assert pc_exec["type"] == "execute"
            assert pc_exec["action"] == "lock"

            ws_pc.send_json({
                "type": "result",
                "command_id": pc_exec["command_id"],
                "status": "ok",
                "data": {"locked": True}
            })

            # Phone receives result-aware reply
            final_reply = ws_voice.receive_json()
            assert final_reply["type"] == "reply"
            assert "Locked windows." in final_reply["text"]
            assert final_reply["expect_reply"] is False

            done_msg = ws_voice.receive_json()
            assert done_msg["type"] == "done"


def test_voice_ws_trailing_frames_after_endpoint_do_not_replay(client, monkeypatch):
    from hub.voice.vad import VADDetector
    from tests.test_vad import _configure_vad_backend

    orig_init_model = VADDetector._init_model

    def _deterministic_init_model(self):
        orig_init_model(self)
        _configure_vad_backend(self, "silero_model", monkeypatch)

    monkeypatch.setattr(VADDetector, "_init_model", _deterministic_init_model)

    phone, _ = register_user_phone_and_pc(client)
    stt_orchestrator.mock_provider.set_transcript("ping")
    calls_before = stt_orchestrator.mock_provider.call_count

    tkt_phone = get_ticket(client, phone["token"])
    with client.websocket_connect(f"/voice?ticket={tkt_phone}") as ws_voice:
        ws_voice.send_json({"type": "voice_start", "mode": "hotkey", "tts": "client"})
        assert ws_voice.receive_json()["type"] == "listening"

        # Speech followed by >1500ms silence triggers VAD endpoint_detected
        ws_voice.send_bytes(generate_pcm_sine(duration_sec=0.35))
        for _ in range(18):
            ws_voice.send_bytes(b"\x00\x00" * 1600)  # 100ms silence each -> 1800ms total

        assert ws_voice.receive_json()["type"] == "thinking"
        assert ws_voice.receive_json()["type"] == "final_transcript"
        reply_msg = ws_voice.receive_json()
        assert reply_msg["type"] == "reply"
        assert ws_voice.receive_json()["type"] == "done"

        # Send trailing frames buffered in flight; session must stay idle and not replay STT
        for _ in range(5):
            ws_voice.send_bytes(b"\x00\x00" * 1600)

        ws_voice.send_json({"type": "voice_cancel"})
        cancel_done = ws_voice.receive_json()
        assert cancel_done["type"] == "done"

    assert stt_orchestrator.mock_provider.call_count == calls_before + 1


def test_voice_ws_language_hint_forwarded_to_stt(client):
    phone, _ = register_user_phone_and_pc(client)
    stt_orchestrator.mock_provider.set_transcript("Wi-Fi on chey")

    tkt_phone = get_ticket(client, phone["token"])
    with client.websocket_connect(f"/voice?ticket={tkt_phone}") as ws_voice:
        ws_voice.send_json({
            "type": "voice_start",
            "mode": "push_to_talk",
            "tts": "client",
            "language": "te",
        })
        msg_listening = ws_voice.receive_json()
        assert msg_listening["type"] == "listening"
        assert msg_listening["language"] == "te"

        ws_voice.send_bytes(generate_pcm_sine(duration_sec=0.2))
        ws_voice.send_json({"type": "voice_end"})

        assert ws_voice.receive_json()["type"] == "thinking"
        final_t = ws_voice.receive_json()
        assert final_t["type"] == "final_transcript"
        assert final_t["text"] == "Wi-Fi on chey"
        _ = ws_voice.receive_json()  # reply
        _ = ws_voice.receive_json()  # done

    assert stt_orchestrator.mock_provider.last_language == "te"


def test_is_stt_hallucination_filters_artifacts_but_keeps_commands():
    assert is_stt_hallucination("") is True
    assert is_stt_hallucination("...") is True
    assert is_stt_hallucination("Thank you.") is True
    assert is_stt_hallucination("Thanks for watching!") is True
    assert is_stt_hallucination("you") is True
    assert is_stt_hallucination("bye") is True

    assert is_stt_hallucination("okay") is False
    assert is_stt_hallucination("lock my pc") is False
    assert is_stt_hallucination("Wi-Fi on chey") is False


def test_voice_ws_ignores_whisper_hallucination_on_silence(client):
    phone, _ = register_user_phone_and_pc(client)
    stt_orchestrator.mock_provider.set_transcript("Thank you.")

    tkt_phone = get_ticket(client, phone["token"])
    with client.websocket_connect(f"/voice?ticket={tkt_phone}") as ws_voice:
        ws_voice.send_json({"type": "voice_start", "mode": "wake_word", "tts": "client"})
        assert ws_voice.receive_json()["type"] == "listening"

        ws_voice.send_bytes(generate_pcm_sine(duration_sec=0.2))
        ws_voice.send_json({"type": "voice_end"})

        assert ws_voice.receive_json()["type"] == "thinking"
        assert ws_voice.receive_json()["type"] == "final_transcript"
        # No bogus LLM error reply or TTS self-trigger: ends directly with done
        assert ws_voice.receive_json()["type"] == "done"


def test_voice_ws_manual_push_to_talk_tiny_audio_returns_no_speech(client):
    phone, _ = register_user_phone_and_pc(client)
    tkt_phone = get_ticket(client, phone["token"])
    with client.websocket_connect(f"/voice?ticket={tkt_phone}") as ws_voice:
        ws_voice.send_json({"type": "voice_start", "mode": "push_to_talk", "tts": "client"})
        assert ws_voice.receive_json()["type"] == "listening"

        # Stop immediately before speaking (<1600 bytes)
        ws_voice.send_bytes(b"\x00\x00" * 20)
        ws_voice.send_json({"type": "voice_end"})

        assert ws_voice.receive_json()["type"] == "thinking"
        err_msg = ws_voice.receive_json()
        assert err_msg["type"] == "error"
        assert err_msg["code"] == "no_speech"


def test_voice_ws_pure_silence_skips_stt_and_stt_error_is_sanitized(client):
    from hub.voice.stt.base import STTProvider

    phone, _ = register_user_phone_and_pc(client)
    calls_before = stt_orchestrator.mock_provider.call_count
    tkt_phone = get_ticket(client, phone["token"])

    # 1. Pure zero digital silence (>=1600 bytes) must return no_speech without hitting STT
    with client.websocket_connect(f"/voice?ticket={tkt_phone}") as ws_voice:
        ws_voice.send_json({"type": "voice_start", "mode": "push_to_talk", "tts": "client"})
        assert ws_voice.receive_json()["type"] == "listening"
        ws_voice.send_bytes(b"\x00\x00" * 1600)
        ws_voice.send_json({"type": "voice_end"})
        assert ws_voice.receive_json()["type"] == "thinking"
        err_msg = ws_voice.receive_json()
        assert err_msg["type"] == "error"
        assert err_msg["code"] == "no_speech"
    assert stt_orchestrator.mock_provider.call_count == calls_before

    # 2. STT unavailability yields friendly user-facing error without raw tracebacks
    class UnavailableSTT(STTProvider):
        name = "unavailable_test"

        async def transcribe(self, pcm_bytes, sample_rate=16000, language="auto"):
            raise RuntimeError("faster-whisper is not installed for local STT")

    stt_orchestrator.mock_provider = UnavailableSTT()
    tkt_phone2 = get_ticket(client, phone["token"])
    with client.websocket_connect(f"/voice?ticket={tkt_phone2}") as ws_voice2:
        ws_voice2.send_json({"type": "voice_start", "mode": "push_to_talk", "tts": "client"})
        assert ws_voice2.receive_json()["type"] == "listening"
        ws_voice2.send_json({"type": "set_language", "language": "te"})
        lang_ack = ws_voice2.receive_json()
        assert lang_ack == {"type": "language_updated", "language": "te"}

        ws_voice2.send_bytes(generate_pcm_sine(duration_sec=0.2))
        ws_voice2.send_json({"type": "voice_end"})
        assert ws_voice2.receive_json()["type"] == "thinking"
        stt_err = ws_voice2.receive_json()
        assert stt_err["type"] == "error"
        assert stt_err["code"] == "stt_failed"
        assert "ONEBRIDGE_GEMINI_API_KEY" in stt_err["message"]


def test_format_stt_error_message_sanitizes_all_failure_modes():
    from hub.voice.ws_voice import format_stt_error_message

    assert "ONEBRIDGE_GEMINI_STT_MODEL" in format_stt_error_message(LookupError("Gemini STT model unavailable (404) raw=secret"))
    assert "temporarily unavailable" in format_stt_error_message(ConnectionError("STT circuit breaker open"))
    assert "timed out" in format_stt_error_message(TimeoutError("Gemini STT request timed out"))
    assert "authentication failed" in format_stt_error_message(PermissionError("Gemini STT auth error 403"))
    assert "busy" in format_stt_error_message(RuntimeError("Gemini STT rate limit 429"))
    assert "Check your connection" in format_stt_error_message(ConnectionError("Gemini STT network error"))
    assert "unavailable" in format_stt_error_message(RuntimeError("faster-whisper is not installed for local STT"))
