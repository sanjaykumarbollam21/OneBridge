import json
import logging
from typing import Any

import httpx
from pydantic import BaseModel

from hub.config import settings
from hub.llm.provider import LLMProvider
from hub.security.redaction import redact_messages

logger = logging.getLogger(__name__)

class GroqProvider(LLMProvider):
    name = "groq"
    is_cloud = True

    def __init__(
        self,
        api_key: str | None = None,
        model: str = "llama-3.3-70b-versatile",
        transport: httpx.AsyncBaseTransport | None = None,
    ):
        self.api_key = settings.GROQ_API_KEY if api_key is None else api_key
        self.model = model
        self.base_url = "https://api.groq.com/openai/v1/chat/completions"
        self._transport = transport

    async def complete(
        self,
        messages: list[dict[str, str]],
        schema: type[BaseModel] | dict[str, Any] | None = None
    ) -> str | dict[str, Any] | list[dict[str, Any]]:
        if not self.api_key:
            raise ValueError("Groq API key not configured")

        safe_messages = redact_messages(messages)
        headers = {
            "Authorization": f"Bearer {self.api_key}",
            "Content-Type": "application/json"
        }

        payload: dict[str, Any] = {
            "model": self.model,
            "messages": safe_messages,
            "temperature": 0.1
        }

        if schema is not None:
            payload["response_format"] = {"type": "json_object"}

        client_kwargs: dict[str, Any] = {"timeout": 10.0}
        if self._transport is not None:
            client_kwargs["transport"] = self._transport

        async with httpx.AsyncClient(**client_kwargs) as client:
            resp = await client.post(self.base_url, headers=headers, json=payload)
            if resp.status_code != 200:
                raise RuntimeError(f"Groq API error {resp.status_code}")
            data = resp.json()
            content = data["choices"][0]["message"]["content"]

            if schema is not None:
                try:
                    return json.loads(content)
                except json.JSONDecodeError as e:
                    raise ValueError(f"Failed to parse JSON from Groq: {type(e).__name__}")
            return content
