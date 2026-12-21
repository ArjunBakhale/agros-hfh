import asyncio
import json
import os
from uuid import UUID, uuid4

import httpx
import pytest
from pydantic import ValidationError

from dialogue import CheckIn, respond
from settings import Settings
from tools_api import Tools


def config() -> Settings:
    return Settings.model_validate(
        dict(
            environment="test",
            api_internal_base_url="http://local",
            api_service_token="x" * 32,
            bedrock_model_id="fixture",
        )
    )


def test_configuration():
    assert config().stt_model == "deepgram/nova-3-medical"
    with pytest.raises(ValidationError):
        Settings.model_validate({**config().model_dump(), "environment": "production"})


@pytest.mark.parametrize("environment", ["staging", "production"])
async def test_hosted_bootstrap_rejects_dispatch_without_runtime_secrets(environment):
    from unittest.mock import AsyncMock, Mock

    from livekit.agents import AgentServer, JobRequest

    from agent import entrypoint, register
    from settings import Startup

    server = Mock(spec=AgentServer)
    register(server, Startup(environment=environment, agent_mode="bootstrap"))
    (handler,) = server.rtc_session.call_args.args
    options = server.rtc_session.call_args.kwargs
    assert options["agent_name"] == "agros-bootstrap"
    request = AsyncMock(spec=JobRequest)
    await options["on_request"](request)
    request.reject.assert_awaited_once_with()
    request.accept.assert_not_awaited()
    with pytest.raises(RuntimeError, match="cannot start"):
        await handler(Mock())

    with pytest.raises(ValidationError):
        Startup(environment="local", agent_mode="bootstrap")
    register(server, Startup(environment="staging"))
    server.rtc_session.assert_called_with(entrypoint, agent_name="agros-education")


@pytest.mark.parametrize("environment", ["staging", "production"])
def test_hosted_startup_probes_before_registering(monkeypatch, environment):
    from unittest.mock import AsyncMock, Mock

    import agent

    monkeypatch.setattr(agent.sys, "argv", ["agent.py", "start"])
    monkeypatch.setenv("ENVIRONMENT", environment)
    monkeypatch.setenv("AGENT_MODE", "active")
    settings = Mock()
    monkeypatch.setattr(agent, "Settings", Mock(return_value=settings))
    monkeypatch.setattr(agent.logging, "disable", Mock())
    monkeypatch.setattr(agent, "AgentServer", Mock())
    monkeypatch.setattr(agent.cli, "run_app", Mock())
    register = Mock()
    monkeypatch.setattr(agent, "register", register)
    probe = AsyncMock(side_effect=RuntimeError("API unavailable"))
    monkeypatch.setattr(agent, "verify_private_api", probe)

    with pytest.raises(RuntimeError, match="API unavailable"):
        agent.main()
    probe.assert_awaited_once_with(settings)
    register.assert_not_called()
    agent.cli.run_app.assert_not_called()


@pytest.mark.parametrize(
    "intent",
    [
        "clinical",
        "invented free text",
        "follow-up",
        "equipment-demo",
        "end",
        "interest",
        "emergency",
    ],
)
async def test_dispatch(intent: str):
    paths = []
    interest_topics = []

    def handle(req: httpx.Request) -> httpx.Response:
        paths.append(req.url.path)
        if req.url.path.endswith("/interest"):
            interest_topics.append(json.loads(req.content)["topic"])
        return httpx.Response(
            200, json={"answer": "Synthetic equipment demonstration."}
        )

    api = Tools(config(), uuid4(), httpx.MockTransport(handle))

    async def classify(_: str) -> str:
        return intent

    try:
        answer, finished = await respond("synthetic input", classify, api, CheckIn())
        assert finished == (intent == "end")
        assert "invented free text" not in answer
        if intent in ("clinical", "invented free text", "follow-up"):
            assert paths[-1].endswith("/follow-up")
        if intent == "equipment-demo":
            assert paths == ["/v1/education/equipment-demo"]
        if intent == "interest":
            assert interest_topics == ["program"]
            assert answer == "Your interest in the education program has been recorded."
    finally:
        await api.client.aclose()


async def test_unavailable_tool():
    async def classify(_: str) -> str:
        return "follow-up"

    api = Tools(config(), uuid4(), httpx.MockTransport(lambda _: httpx.Response(503)))
    try:
        assert (
            "could not complete"
            in (await respond("fixture", classify, api, CheckIn()))[0]
        )
    finally:
        await api.client.aclose()


def test_patient_id_from_metadata():
    from agent import patient_id_from_metadata

    patient_id = uuid4()
    assert patient_id_from_metadata("") is None
    assert patient_id_from_metadata("{}") is None
    assert (
        patient_id_from_metadata(json.dumps({"patientId": str(patient_id)}))
        == patient_id
    )
    for invalid in ("{", "[]", '{"patientId":null}', '{"patientId":"not-a-uuid"}'):
        with pytest.raises(ValueError):
            patient_id_from_metadata(invalid)


@pytest.mark.parametrize(
    ("signal", "program"),
    [
        ("medication-adherence", "medication-management"),
        ("symptom-change", "chronic-care-education"),
        ("care-gap", "preventive-care"),
    ],
)
async def test_recommend_and_enroll(signal: str, program: str):
    requests = []

    def handle(req: httpx.Request) -> httpx.Response:
        requests.append(
            (req.url.path, json.loads(req.content) if req.content else None)
        )
        return httpx.Response(200, json={"answer": "Approved program content."})

    api = Tools(config(), uuid4(), httpx.MockTransport(handle))
    check_in = CheckIn()

    async def classify(text: str) -> str:
        return text

    try:
        assert "not discussed" in (await respond("enroll", classify, api, check_in))[0]
        assert requests == []
        assert await respond(signal, classify, api, check_in) == (
            "Approved program content.",
            False,
        )
        assert await respond("interest", classify, api, check_in) == (
            "Your interest in the education program has been recorded.",
            False,
        )
        expected = [(api.call_path + "/signals", {"signal": signal})]
        if signal == "symptom-change":
            expected.append((api.call_path + "/follow-up", {"reason": "clinical"}))
        expected.extend(
            [
                (
                    api.call_path + "/referrals",
                    {"program": program, "signal": signal, "status": "recommended"},
                ),
                ("/v1/education/" + program, None),
                (api.call_path + "/interest", {"topic": "program"}),
            ]
        )
        assert requests == expected
        assert "are enrolled" in (await respond("enroll", classify, api, check_in))[0]
        assert requests == [
            *expected,
            (
                api.call_path + "/referrals",
                {"program": program, "signal": signal, "status": "enrolled"},
            ),
        ]
    finally:
        await api.client.aclose()


async def test_wellness_signal_and_failed_recommendation():
    requests = []

    def handle(req: httpx.Request) -> httpx.Response:
        requests.append((req.url.path, json.loads(req.content)))
        return httpx.Response(503 if req.url.path.endswith("/referrals") else 204)

    api = Tools(config(), uuid4(), httpx.MockTransport(handle))
    check_in = CheckIn()

    async def classify(text: str) -> str:
        return text

    try:
        assert (
            "things are going well"
            in (await respond("wellness-ok", classify, api, check_in))[0]
        )
        assert check_in.recommendation is None
        assert requests == [(api.call_path + "/signals", {"signal": "wellness-ok"})]
        assert (
            "could not complete"
            in (await respond("care-gap", classify, api, check_in))[0]
        )
        assert check_in.recommendation is None
        assert "not discussed" in (await respond("enroll", classify, api, check_in))[0]
        assert requests[-1] == (
            api.call_path + "/referrals",
            {
                "program": "preventive-care",
                "signal": "care-gap",
                "status": "recommended",
            },
        )
    finally:
        await api.client.aclose()


@pytest.mark.skipif(
    os.getenv("AGROS_INTEGRATION") != "1",
    reason="Run make smoke against the local stack",
)
async def test_real_api():
    cfg = Settings.model_validate(
        dict(
            environment="test",
            api_internal_base_url="http://127.0.0.1:8080",
            api_service_token=os.environ["API_SERVICE_TOKEN"],
            bedrock_model_id="fixture",
        )
    )
    call_id = uuid4()
    api = Tools(cfg, call_id)
    patient_id = UUID("00000000-0000-4000-8000-000000000003")
    check_in = CheckIn()

    async def classify(text: str) -> str:
        return {
            "synthetic program question": "program",
            "synthetic clinical question": "clinical",
            "synthetic changed symptom": "symptom-change",
            "synthetic enrollment request": "enroll",
            "synthetic goodbye": "end",
        }[text]

    try:
        await api.start(patient_id=patient_id)
        assert (
            "demonstration"
            in (await respond("synthetic program question", classify, api, check_in))[0]
        )
        await api.record_patient_interest()
        message, finished = await respond(
            "synthetic clinical question", classify, api, check_in
        )
        assert "human follow-up" in message and not finished
        message, finished = await respond(
            "synthetic changed symptom", classify, api, check_in
        )
        assert "chronic care education program" in message and not finished
        message, finished = await respond(
            "synthetic enrollment request", classify, api, check_in
        )
        assert "are enrolled" in message and not finished
        message, finished = await respond("synthetic goodbye", classify, api, check_in)
        assert "Goodbye" in message and finished
        await api.complete()
        await api.complete()
        async with httpx.AsyncClient() as web:
            async with asyncio.timeout(40):
                while True:
                    detail = await web.get(f"http://127.0.0.1:3000/calls/{call_id}")
                    assert detail.status_code == 200 and str(call_id) in detail.text
                    if "Worker processed" in detail.text:
                        for expected in (
                            "patient-001",
                            "symptom-change",
                            "chronic-care-education",
                            "enrolled",
                            "clinical",
                        ):
                            assert expected in detail.text
                        break
                    await asyncio.sleep(1)
            data = await web.get(
                f"http://127.0.0.1:8080/v1/calls/{call_id}",
                headers={"Authorization": "Bearer " + os.environ["WEB_READ_TOKEN"]},
            )
            data.raise_for_status()
            outcome = data.json()
            assert outcome["patientId"] == str(patient_id)
            assert outcome["patientExternalId"] == "patient-001"
            assert outcome["signals"] == ["symptom-change"]
            assert outcome["referrals"] == [
                {
                    "program": "chronic-care-education",
                    "signal": "symptom-change",
                    "status": "enrolled",
                }
            ]
            assert outcome["interests"] == ["program"]
            assert outcome["followUps"] == ["clinical"]
            assert outcome["processedAt"]
    finally:
        await api.client.aclose()


async def test_sdk_boot_with_offline_providers():
    from unittest.mock import MagicMock

    from livekit.agents import AgentSession, llm, stt, tts

    from agent import Educator

    class FixtureAgent(Educator):
        async def classify(self, text: str) -> str:
            return "program"

    model = MagicMock(spec=llm.LLM)
    model.metrics_metadata = {"model_name": "fixture", "model_provider": "fixture"}
    voice = MagicMock(spec=tts.TTS)
    voice.metrics_metadata = model.metrics_metadata
    api = Tools(
        config(),
        uuid4(),
        httpx.MockTransport(
            lambda _: httpx.Response(200, json={"answer": "Synthetic test response."})
        ),
    )
    try:
        async with AgentSession(
            llm=model,
            stt=MagicMock(spec=stt.STT),
            tts=voice,
            preemptive_generation=False,
        ) as session:
            await session.start(agent=FixtureAgent(api, model), record=False)
            await session.run(user_input="Synthetic program question")
            assert any(
                getattr(item, "text_content", None) == "Synthetic test response."
                for item in session.history.items
            )
    finally:
        await api.client.aclose()
