from unittest.mock import AsyncMock, Mock
from uuid import uuid4

import pytest
from livekit import api

from agent import metadata_id, patient_id_from_metadata
from outbound import EDUCATION_AGENT, SYNTHETIC_PATIENT_ID, call_fixture, run


async def test_outbound_dials_once_then_dispatches_patient_linked_educator():
    call_id = uuid4()
    client = Mock()
    dispatch = client.agent_dispatch.create_dispatch = AsyncMock()

    async def dial(request):
        assert request.sip_trunk_id == "ST_fixture"
        assert request.sip_number == "+12025550100"
        assert request.sip_call_to == "+12025550101"
        assert request.room_name == f"checkin-{call_id}"
        assert request.wait_until_answered and request.hide_phone_number
        assert request.media_encryption == api.SIP_MEDIA_ENCRYPT_REQUIRE
        assert request.max_call_duration.seconds == 300
        dispatch.assert_not_called()

    client.sip.create_sip_participant = AsyncMock(side_effect=dial)
    await call_fixture(client, call_id, "ST_fixture", "+12025550100", "+12025550101")
    client.sip.create_sip_participant.assert_awaited_once()
    dispatch.assert_awaited_once()
    request = dispatch.await_args.args[0]
    assert request.room == f"checkin-{call_id}"
    assert request.agent_name == EDUCATION_AGENT
    assert patient_id_from_metadata(request.metadata) == SYNTHETIC_PATIENT_ID
    assert metadata_id(request.metadata, "callId") == call_id


async def test_outbound_does_not_dispatch_or_redial_after_dial_timeout():
    client = Mock()
    client.sip.create_sip_participant = AsyncMock(side_effect=TimeoutError)
    client.agent_dispatch.create_dispatch = AsyncMock()
    with pytest.raises(TimeoutError):
        await call_fixture(
            client, uuid4(), "ST_fixture", "+12025550100", "+12025550101"
        )
    client.sip.create_sip_participant.assert_awaited_once()
    client.agent_dispatch.create_dispatch.assert_not_called()


async def test_outbound_requires_explicit_approval(monkeypatch):
    monkeypatch.setattr("sys.argv", ["outbound.py"])
    create_client = Mock()
    monkeypatch.setattr(api, "LiveKitAPI", create_client)
    with pytest.raises(SystemExit, match="2"):
        await run()
    create_client.assert_not_called()
