import re

from pydantic import BaseModel, Field

from hub.skills.base import Skill, skill_registry

EMERGENCY_NUMBERS: set[str] = {
    "112",
    "911",
    "999",
    "100",
    "101",
    "102",
    "108",
    "181",
    "1091",
    "1098",
}


def is_emergency_number(value: str) -> bool:
    digits = re.sub(r"\D", "", value or "")
    return digits in EMERGENCY_NUMBERS


class AnswerCallParams(BaseModel):
    call_id: str | None = Field(None, description="Optional incoming call ID")


class AnswerCallSkill(Skill):
    name = "answer_call"
    description = "Answer an incoming phone call on the paired Android phone"
    parameters = AnswerCallParams
    supported_platforms = ["android"]
    default_target = "phone"
    confirmation = "soft"
    action = "answer_call"


class RejectCallParams(BaseModel):
    call_id: str | None = Field(None, description="Optional incoming or active call ID")


class RejectCallSkill(Skill):
    name = "reject_call"
    description = "Reject or end a phone call on the paired Android phone"
    parameters = RejectCallParams
    supported_platforms = ["android"]
    default_target = "phone"
    confirmation = "none"
    action = "reject_call"


class MakeCallParams(BaseModel):
    recipient: str = Field(..., min_length=1, description="Contact name or phone number to call")
    number: str | None = Field(None, description="Optional explicit phone number")


class MakeCallSkill(Skill):
    name = "make_call"
    description = "Place an outgoing phone call from the paired Android phone"
    parameters = MakeCallParams
    supported_platforms = ["android"]
    default_target = "phone"
    confirmation = "hard"
    action = "make_call"


def register_call_skills() -> None:
    skill_registry.register(AnswerCallSkill())
    skill_registry.register(RejectCallSkill())
    skill_registry.register(MakeCallSkill())
