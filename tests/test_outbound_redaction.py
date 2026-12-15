import json
import logging

import httpx
import pytest

from hub.intent.resolver import intent_resolver
from hub.llm import (
    GeminiProvider,
    GroqProvider,
    MockLLMProvider,
    OllamaProvider,
    llm_orchestrator,
)
from hub.security.redaction import (
    REDACTED_CARD,
    REDACTED_OTP,
    REDACTED_PHONE,
    REDACTED_SECRET,
    redact_messages,
    redact_outbound_text,
)
from hub.skills import init_skills
from hub.skills.base import skill_registry
from hub.voice.stt import (
    GeminiSTTProvider,
    STTProvider,
    build_stt_prompt,
    stt_orchestrator,
)


def test_redact_outbound_text_covers_otp_cards_phones_and_secrets():
    sample = (
        "My OTP is 482910, mera otp 556677 hai, my pin is 1234, and backup verification code: 918273 (also 482 910 otp). "
        "Card is 4111-1111-1111-1111 or 3782 822463 10005. "
        "Call +91 98765 43210 or (415) 555-2671 or 9876543210. "
        "Secret key AIzaSyD1234567890abcdefghijk and gsk_AbCdEfGhIjKlMnOpQrSt "
        "and password: MySuperPassword1, ONEBRIDGE_GEMINI_API_KEY=gem_secret_xyz, "
        "https://example.com/api?key=QuerySecret999 "
        "and Bearer eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjMifQ.sig12345678."
    )
    redacted = redact_outbound_text(sample)

    for raw in (
        "482910",
        "556677",
        "1234",
        "918273",
        "482 910",
        "4111-1111-1111-1111",
        "3782 822463 10005",
        "+91 98765 43210",
        "(415) 555-2671",
        "9876543210",
        "AIzaSyD1234567890abcdefghijk",
        "gsk_AbCdEfGhIjKlMnOpQrSt",
        "MySuperPassword1",
        "gem_secret_xyz",
        "QuerySecret999",
        "eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjMifQ.sig12345678",
    ):
        assert raw not in redacted

    assert REDACTED_OTP in redacted
    assert REDACTED_CARD in redacted
    assert REDACTED_PHONE in redacted
    assert REDACTED_SECRET in redacted


def test_redact_outbound_text_preserves_normal_commands_and_skill_specs():
    init_skills()
    benign = [
        "set volume to 75",
        "set timer for 10 minutes",
        "open password manager",
        "the password is wrong",
        "open downloads folder",
        "lock my pc",
        "call Mom",
        build_stt_prompt("auto"),
        json.dumps(skill_registry.to_llm_specs()),
    ]
    for item in benign:
        assert redact_outbound_text(item) == item


@pytest.mark.asyncio
async def test_cloud_llm_providers_redact_while_local_ollama_receives_raw(caplog):
    raw_secret = "AIzaSySecretKey1234567890abcdef"
    raw_phone = "+919876501234"
    raw_otp = "654321"
    raw_card = "4111 2222 3333 4444"
    raw_prompt = (
        f"Send SMS to {raw_phone} with OTP is {raw_otp}, "
        f"card {raw_card}, and api key {raw_secret}"
    )
    messages = [{"role": "user", "content": raw_prompt}]

    gemini_bodies: list[dict] = []
    groq_bodies: list[dict] = []
    ollama_bodies: list[dict] = []

    def gemini_handler(request: httpx.Request) -> httpx.Response:
        gemini_bodies.append(json.loads(request.content.decode("utf-8")))
        return httpx.Response(
            200,
            json={"candidates": [{"content": {"parts": [{"text": '{"skill": "lock_device", "params": {}}'}]}}]},
        )

    def groq_handler(request: httpx.Request) -> httpx.Response:
        groq_bodies.append(json.loads(request.content.decode("utf-8")))
        return httpx.Response(
            200,
            json={"choices": [{"message": {"content": '{"skill": "lock_device", "params": {}}'}}]},
        )

    def ollama_handler(request: httpx.Request) -> httpx.Response:
        ollama_bodies.append(json.loads(request.content.decode("utf-8")))
        return httpx.Response(
            200,
            json={"message": {"content": '{"skill": "lock_device", "params": {}}'}},
        )

    with caplog.at_level(logging.DEBUG):
        gem = GeminiProvider(api_key="gem-test-key", transport=httpx.MockTransport(gemini_handler))
        await gem.complete(messages, schema={"type": "object"})

        grq = GroqProvider(api_key="grq-test-key", transport=httpx.MockTransport(groq_handler))
        await grq.complete(messages, schema={"type": "object"})

        oll = OllamaProvider(transport=httpx.MockTransport(ollama_handler))
        await oll.complete(messages, schema={"type": "object"})

    # Caller message object must not be mutated
    assert messages[0]["content"] == raw_prompt

    gem_sent = gemini_bodies[0]["contents"][0]["parts"][0]["text"]
    grq_sent = groq_bodies[0]["messages"][0]["content"]
    oll_sent = ollama_bodies[0]["messages"][0]["content"]

    for sent in (gem_sent, grq_sent):
        for secret in (raw_secret, raw_phone, raw_otp, raw_card):
            assert secret not in sent
        assert REDACTED_PHONE in sent
        assert REDACTED_OTP in sent
        assert REDACTED_CARD in sent
        assert REDACTED_SECRET in sent

    # Local Ollama keeps unredacted prompt
    assert oll_sent == raw_prompt

    # Never log raw transcripts, secrets, or API keys
    for secret in (raw_secret, raw_phone, raw_otp, raw_card, "gem-test-key", "grq-test-key"):
        assert secret not in caplog.text


@pytest.mark.asyncio
async def test_orchestrator_failover_redacts_cloud_only_not_local():
    raw_prompt = "Text +919876543210 that my OTP is 778899 and token ghp_1234567890abcdefghij1234"
    messages = [{"role": "user", "content": raw_prompt}]

    cloud_mock = MockLLMProvider(responses=[RuntimeError("cloud down")], is_cloud=True)
    cloud_mock.name = "cloud_test"
    local_mock = MockLLMProvider(responses=[{"skill": "lock_device", "params": {}}], is_cloud=False)
    local_mock.name = "local_test"

    result = await llm_orchestrator.complete_with_fallback(
        messages=messages,
        schema={"type": "object"},
        custom_providers=[cloud_mock, local_mock],
    )
    assert result["skill"] == "lock_device"

    cloud_seen = cloud_mock.call_history[0]["messages"][0]["content"]
    local_seen = local_mock.call_history[0]["messages"][0]["content"]

    assert "+919876543210" not in cloud_seen
    assert "778899" not in cloud_seen
    assert "ghp_1234567890abcdefghij1234" not in cloud_seen
    assert local_seen == raw_prompt


@pytest.mark.asyncio
async def test_cloud_stt_prompt_redacted_and_local_stt_preserved():
    seen_prompts: list[str] = []

    def handler(request: httpx.Request) -> httpx.Response:
        body = json.loads(request.content.decode("utf-8"))
        seen_prompts.append(body["contents"][0]["parts"][0]["text"])
        return httpx.Response(
            200,
            json={"candidates": [{"content": {"parts": [{"text": "lock my pc"}]}}]},
        )

    class LocalEchoSTT(STTProvider):
        name = "local_whisper"
        is_cloud = False

        def __init__(self):
            self.seen_prompt = None

        async def transcribe(self, pcm_bytes, sample_rate=16000, language="auto", prompt=None):
            self.seen_prompt = prompt
            return "lock my pc"

    raw_hint = "User phone +919876543210 OTP 123456 card 4111-1111-1111-1111 secret sk-proj-abcdef1234567890"
    gem_stt = GeminiSTTProvider(api_key="gem-stt-key", transport=httpx.MockTransport(handler))
    out = await stt_orchestrator.transcribe_with_fallback(
        pcm_bytes=b"\x01\x02" * 1600,
        custom_providers=[gem_stt],
        language="en",
        prompt=raw_hint,
    )
    assert out == "lock my pc"
    assert "+919876543210" not in seen_prompts[0]
    assert "123456" not in seen_prompts[0]
    assert "4111-1111-1111-1111" not in seen_prompts[0]
    assert "sk-proj-abcdef1234567890" not in seen_prompts[0]
    assert REDACTED_PHONE in seen_prompts[0]
    assert REDACTED_OTP in seen_prompts[0]
    assert REDACTED_CARD in seen_prompts[0]
    assert REDACTED_SECRET in seen_prompts[0]

    local_stt = LocalEchoSTT()
    await stt_orchestrator.transcribe_with_fallback(
        pcm_bytes=b"\x01\x02" * 1600,
        custom_providers=[local_stt],
        language="en",
        prompt=raw_hint,
    )
    assert local_stt.seen_prompt == raw_hint


@pytest.mark.asyncio
async def test_local_skill_execution_not_broken_by_outbound_redaction():
    init_skills()

    intents_sms = await intent_resolver.resolve(
        text="send sms to +919876543210 saying my OTP is 482910",
        sender_platform="windows",
    )
    assert len(intents_sms) == 1
    assert intents_sms[0].skill.name == "send_sms"
    assert intents_sms[0].params["recipient"] == "+919876543210"
    assert "482910" in intents_sms[0].params["text"]

    intents_call = await intent_resolver.resolve(
        text="call 9876543210",
        sender_platform="windows",
    )
    assert len(intents_call) == 1
    assert intents_call[0].skill.name == "make_call"
    assert intents_call[0].params["recipient"] == "9876543210"

    # Deep copy check on redact_messages helper
    original = [{"role": "user", "content": "otp 123456"}]
    redacted = redact_messages(original)
    assert original[0]["content"] == "otp 123456"
    assert redacted[0]["content"] == f"otp {REDACTED_OTP}"
