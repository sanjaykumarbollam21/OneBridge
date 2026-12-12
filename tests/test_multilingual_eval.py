"""Mixed-language short command evaluation harness (EN, Hindi/Hinglish, Telugu, Tenglish)."""

import asyncio
from dataclasses import dataclass

import pytest

from hub.intent.resolver import intent_resolver
from hub.intent.rules import load_yaml_patterns, match_rules
from hub.skills import init_skills


@dataclass(frozen=True)
class EvalCase:
    lang: str
    phrase: str
    sender_platform: str
    expected_skill: str
    expected_params: dict
    expected_target: str | None = None
    expected_confirmation: str | None = None


MULTILINGUAL_EVAL_CASES: list[EvalCase] = [
    # English
    EvalCase("en", "call Mom", "windows", "make_call", {"recipient": "Mom"}, "android", "hard"),
    EvalCase("en", "Open WhatsApp.", "windows", "open_app", {"app_name": "WhatsApp"}, "windows", "none"),
    EvalCase("en", "turn on wifi", "windows", "quick_settings", {"setting": "wifi", "state": "on"}, "android", "none"),
    EvalCase("en", "take a screenshot", "android", "pc_file_and_system", {"operation": "screenshot"}, "windows", "none"),
    # Hindi / Hinglish
    EvalCase("hi", "Mom ko call karo", "windows", "make_call", {"recipient": "Mom"}, "android", "hard"),
    EvalCase("hi", "10 minutes ka timer lagao", "android", "set_timer", {"duration": "10 minutes"}, None, "none"),
    EvalCase("hi", "dnd band karo", "windows", "toggle_dnd", {"state": "off"}, "android", "none"),
    EvalCase("hi", "torch jalao", "windows", "toggle_flashlight", {"state": "on"}, "android", "none"),
    EvalCase("hi", "pc lock karo", "android", "lock_device", {}, "windows", "hard"),
    EvalCase("hi", "screenshot le lo", "android", "pc_file_and_system", {"operation": "screenshot"}, "windows", "none"),
    EvalCase("hi", "mobile data off karo", "windows", "quick_settings", {"setting": "data", "state": "off"}, "android", "none"),
    EvalCase("hi", "5:30 am ka alarm lagao", "windows", "set_alarm", {"time": "5:30 am"}, "android", "none"),
    # Tenglish (Telugu-English code-mixing)
    EvalCase("tenglish", "Amma ki call chey", "windows", "make_call", {"recipient": "Amma"}, "android", "hard"),
    EvalCase("tenglish", "112 ki call chey", "windows", "make_call", {"recipient": "112"}, "android", "hard"),
    EvalCase("tenglish", "Alice ki whatsapp lo reaching soon pampu", "windows", "send_whatsapp", {"recipient": "Alice", "message": "reaching soon"}, "android", "hard"),
    EvalCase("tenglish", "5 minutes timer pettu", "windows", "set_timer", {"duration": "5 minutes"}, None, "none"),
    EvalCase("tenglish", "Wi-Fi on chey", "windows", "quick_settings", {"setting": "wifi", "state": "on"}, "android", "none"),
    EvalCase("tenglish", "mobile data off chey", "windows", "quick_settings", {"setting": "data", "state": "off"}, "android", "none"),
    EvalCase("tenglish", "bluetooth on cheyyi", "windows", "quick_settings", {"setting": "bluetooth", "state": "on"}, "android", "none"),
    EvalCase("tenglish", "brightness 70 pettu", "windows", "quick_settings", {"setting": "brightness", "value": 70}, "android", "none"),
    EvalCase("tenglish", "dnd pettu", "windows", "toggle_dnd", {"state": "on"}, "android", "none"),
    EvalCase("tenglish", "music aapu", "windows", "media_control", {"command": "pause"}, None, "none"),
    EvalCase("tenglish", "tarvata paata", "windows", "media_control", {"command": "next"}, None, "none"),
    EvalCase("tenglish", "screenshot teeyi", "android", "pc_file_and_system", {"operation": "screenshot"}, "windows", "none"),
    EvalCase("tenglish", "pc lock chey", "android", "lock_device", {}, "windows", "hard"),
    EvalCase("tenglish", "torch veliginchu", "windows", "toggle_flashlight", {"state": "on"}, "android", "none"),
    EvalCase("tenglish", "WhatsApp open chey naa pc lo", "android", "open_app", {"app_name": "WhatsApp"}, "windows", "none"),
    EvalCase("tenglish", "volume 60 pettu", "windows", "set_volume", {"level": 60}, "windows", "none"),
    EvalCase("tenglish", "battery entha undi", "android", "pc_file_and_system", {"operation": "battery_status"}, "windows", "none"),
    # Telugu Unicode script
    EvalCase("te", "వైఫై ఆన్ చెయ్", "windows", "quick_settings", {"setting": "wifi", "state": "on"}, "android", "none"),
    EvalCase("te", "టార్చ్ ఆన్ చెయ్", "windows", "toggle_flashlight", {"state": "on"}, "android", "none"),
    EvalCase("te", "స్క్రీన్‌షాట్ తీసుకో", "android", "pc_file_and_system", {"operation": "screenshot"}, "windows", "none"),
    EvalCase("te", "బ్యాటరీ ఎంత ఉంది", "android", "pc_file_and_system", {"operation": "battery_status"}, "windows", "none"),
    EvalCase("te", "వాల్యూమ్ 45 పెట్టు", "windows", "set_volume", {"level": 45}, "windows", "none"),
    # Tenglish & common Whisper phonetic slips for open_app
    EvalCase("tenglish", "WhatsApp open chey", "android", "open_app", {"app_name": "WhatsApp"}, "android", "none"),
    EvalCase("tenglish", "WhatsApp open cheyyi", "android", "open_app", {"app_name": "WhatsApp"}, "android", "none"),
    EvalCase("tenglish", "What's up open chai?", "android", "open_app", {"app_name": "WhatsApp"}, "android", "none"),
]


async def evaluate_multilingual_dataset() -> dict:
    init_skills()
    load_yaml_patterns(force_reload=True)
    by_lang: dict[str, dict[str, int]] = {}
    failures: list[str] = []

    for case in MULTILINGUAL_EVAL_CASES:
        bucket = by_lang.setdefault(case.lang, {"total": 0, "passed": 0})
        bucket["total"] += 1
        rule_match = match_rules(case.phrase)
        resolved = await intent_resolver.resolve(case.phrase, sender_platform=case.sender_platform)
        ok = True
        if rule_match is None or len(resolved) != 1:
            ok = False
            failures.append(f"[{case.lang}] '{case.phrase}' failed to match/resolve")
        else:
            ri = resolved[0]
            if ri.skill.name != case.expected_skill:
                ok = False
                failures.append(f"[{case.lang}] '{case.phrase}': skill {ri.skill.name} != {case.expected_skill}")
            for k, v in case.expected_params.items():
                if ri.params.get(k) != v:
                    ok = False
                    failures.append(f"[{case.lang}] '{case.phrase}': param {k}={ri.params.get(k)!r} != {v!r}")
            if case.expected_target and ri.target_platform != case.expected_target:
                ok = False
                failures.append(f"[{case.lang}] '{case.phrase}': target {ri.target_platform} != {case.expected_target}")
            if case.expected_confirmation and ri.confirmation_level != case.expected_confirmation:
                ok = False
                failures.append(
                    f"[{case.lang}] '{case.phrase}': confirm {ri.confirmation_level} != {case.expected_confirmation}"
                )
        if ok:
            bucket["passed"] += 1

    total = len(MULTILINGUAL_EVAL_CASES)
    passed = sum(v["passed"] for v in by_lang.values())
    return {"total": total, "passed": passed, "by_lang": by_lang, "failures": failures}


@pytest.mark.asyncio
async def test_multilingual_short_command_eval():
    report = await evaluate_multilingual_dataset()
    assert not report["failures"], f"Evaluation failures: {report['failures']}"
    assert report["passed"] == report["total"]


if __name__ == "__main__":
    summary = asyncio.run(evaluate_multilingual_dataset())
    print(f"Multilingual Short-Command Eval: {summary['passed']}/{summary['total']}")
    for lang_key, stats in summary["by_lang"].items():
        print(f"  {lang_key}: {stats['passed']}/{stats['total']}")
    if summary["failures"]:
        raise SystemExit("\n".join(summary["failures"]))
