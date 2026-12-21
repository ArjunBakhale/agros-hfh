from collections.abc import Awaitable, Callable
from dataclasses import dataclass

import httpx

from tools_api import Tools

GREETING = "Hello. I am an automated assistant calling for a health check-in. How have you been doing with your medication routine, any changes in how you feel, or keeping up with routine care?"
PROGRAMS = {
    "medication-adherence": "medication-management",
    "symptom-change": "chronic-care-education",
    "care-gap": "preventive-care",
}


@dataclass
class CheckIn:
    recommendation: tuple[str, str] | None = None


async def respond(
    text: str,
    classify: Callable[[str], Awaitable[str]],
    tools: Tools,
    check_in: CheckIn,
) -> tuple[str, bool]:
    try:
        intent = await classify(text)
    except Exception:
        intent = "unsupported"
    try:
        if program := PROGRAMS.get(intent):
            await tools.record_health_signal(intent)
            if intent == "symptom-change":
                await tools.request_human_followup("clinical")
            await tools.record_program_referral(program, intent, "recommended")
            answer = await tools.get_education_content(program)
            check_in.recommendation = (program, intent)
            return answer, False
        if intent == "wellness-ok":
            await tools.record_health_signal(intent)
            return (
                "Thank you for checking in. I'm glad to hear things are going well.",
                False,
            )
        if intent in {"program", "equipment-demo", "human-contact"}:
            return await tools.get_education_content(intent), False
        if intent == "end":
            return "Thank you for calling. Goodbye.", True
        if intent == "emergency":
            return (
                "If you may be experiencing an emergency, contact your local emergency service.",
                False,
            )
        if intent in {"enroll", "interest"} and check_in.recommendation:
            program, signal = check_in.recommendation
            await tools.record_program_referral(program, signal, "enrolled")
            return "You are enrolled in the education program we discussed.", False
        if intent == "enroll":
            return "We have not discussed an education program to enroll in yet.", False
        if intent == "interest":
            await tools.record_patient_interest()
            return "Your interest in the education program has been recorded.", False
        reason = {"clinical": "clinical", "follow-up": "requested"}.get(
            intent, "unsupported"
        )
        if reason != "requested":
            await tools.record_unanswered_question(reason)
        await tools.request_human_followup(reason)
        return (
            "I have requested human follow-up. Please speak with your care team for medical questions.",
            False,
        )
    except (httpx.HTTPError, KeyError, ValueError):
        import json

        print(json.dumps({"event": "agent.tool_failure"}), flush=True)
        return (
            "I could not complete that request. Please contact your care team directly.",
            False,
        )
