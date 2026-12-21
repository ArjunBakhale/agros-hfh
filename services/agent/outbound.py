import argparse
import asyncio
import json
import logging
import os
import re
from uuid import UUID, uuid4

from livekit import api

EDUCATION_AGENT = "agros-education"
SYNTHETIC_PATIENT_ID = UUID("00000000-0000-4000-8000-000000000003")


async def call_fixture(
    client: api.LiveKitAPI, call_id: UUID, trunk: str, source: str, destination: str
) -> None:
    room = f"checkin-{call_id}"
    request = api.CreateSIPParticipantRequest(
        sip_trunk_id=trunk,
        sip_number=source,
        sip_call_to=destination,
        room_name=room,
        participant_identity="synthetic-caller",
        hide_phone_number=True,
        wait_until_answered=True,
        media_encryption=api.SIP_MEDIA_ENCRYPT_REQUIRE,
    )
    request.ringing_timeout.seconds = 25
    request.max_call_duration.seconds = 300
    await client.sip.create_sip_participant(request)
    await client.agent_dispatch.create_dispatch(
        api.CreateAgentDispatchRequest(
            agent_name=EDUCATION_AGENT,
            room=room,
            metadata=json.dumps(
                {"callId": str(call_id), "patientId": str(SYNTHETIC_PATIENT_ID)}
            ),
        )
    )


async def run() -> None:
    parser = argparse.ArgumentParser(
        description="Place one approved, synthetic-only check-in call."
    )
    parser.add_argument("--call-approved", action="store_true")
    if not parser.parse_args().call_approved:
        parser.error("--call-approved is required after operator and staff consent")

    required = (
        "LIVEKIT_URL",
        "LIVEKIT_API_KEY",
        "LIVEKIT_API_SECRET",
        "OUTBOUND_ID",
        "TEST_DID",
        "LAB_CALLER",
    )
    values = {key: os.getenv(key, "") for key in required}
    missing = [key for key, value in values.items() if not value]
    if missing:
        parser.error("Missing " + ", ".join(missing))
    if not values["LIVEKIT_URL"].startswith(("wss://", "https://")):
        parser.error("LIVEKIT_URL must use TLS")
    if (
        not all(
            re.fullmatch(r"\+[1-9]\d{1,14}", values[key], flags=re.ASCII)
            for key in ("TEST_DID", "LAB_CALLER")
        )
        or values["TEST_DID"] == values["LAB_CALLER"]
    ):
        parser.error("TEST_DID and LAB_CALLER must be distinct E.164 numbers")

    logging.disable(logging.CRITICAL)
    call_id = uuid4()
    print(f"Synthetic check-in call ID: {call_id}", flush=True)
    try:
        async with api.LiveKitAPI(
            url=values["LIVEKIT_URL"],
            api_key=values["LIVEKIT_API_KEY"],
            api_secret=values["LIVEKIT_API_SECRET"],
            failover=False,
        ) as client:
            await call_fixture(
                client,
                call_id,
                values["OUTBOUND_ID"],
                values["TEST_DID"],
                values["LAB_CALLER"],
            )
    except Exception:
        raise SystemExit(
            "Dial or dispatch did not confirm. Inspect the room and carrier status before retrying."
        ) from None
    print("Answered and educator dispatch accepted; verify the call outcome.")


if __name__ == "__main__":
    asyncio.run(run())
