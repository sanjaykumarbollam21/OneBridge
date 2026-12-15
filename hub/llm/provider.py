from abc import ABC, abstractmethod
from typing import Any

from pydantic import BaseModel


class LLMProvider(ABC):
    name: str
    is_cloud: bool = False

    @abstractmethod
    async def complete(
        self,
        messages: list[dict[str, str]],
        schema: type[BaseModel] | dict[str, Any] | None = None
    ) -> str | dict[str, Any] | list[dict[str, Any]]:
        """
        Execute completion with the given messages.
        If schema is provided, return structured dict or list.
        """

class MockLLMProvider(LLMProvider):
    """
    Test/mock provider that returns programmed responses or simple heuristic fallbacks.
    """
    name = "mock"

    def __init__(self, responses: list[Any] | None = None, is_cloud: bool = False):
        self.responses: list[Any] = responses or []
        self.call_history: list[dict[str, Any]] = []
        self.is_cloud = is_cloud

    def set_response(self, response: Any):
        self.responses = [response]

    async def complete(
        self,
        messages: list[dict[str, str]],
        schema: type[BaseModel] | dict[str, Any] | None = None
    ) -> str | dict[str, Any] | list[dict[str, Any]]:
        self.call_history.append({"messages": messages, "schema": schema})
        if self.responses:
            res = self.responses.pop(0)
            if isinstance(res, Exception):
                raise res
            return res
        return {
            "skill": "lock_device",
            "params": {},
            "target": "pc",
            "confidence": 0.95
        }
