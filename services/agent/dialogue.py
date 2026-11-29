from collections.abc import Awaitable, Callable

import httpx

from tools_api import Tools

GREETING = "Hello. I am an automated educational assistant for a synthetic demonstration. You can ask about the program or request human follow-up."


async def respond(
    text: str, classify: Callable[[str], Awaitable[str]], tools: Tools
) -> tuple[str, bool]:
    try:
        intent = await classify(text)
    except Exception:
        intent = "unsupported"
    try:
        if intent in {"program", "equipment-demo", "human-contact"}:
            return await tools.get_education_content(intent), False
        if intent == "end":
            return "Thank you for calling. Goodbye.", True
        if intent == "emergency":
            return (
                "If you may be experiencing an emergency, contact your local emergency service.",
                False,
            )
        if intent == "interest":
            await tools.record_patient_interest()
            return "Your interest in a demonstration has been recorded.", False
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
            "I could not complete that request. Please contact the demonstration team directly.",
            False,
        )
