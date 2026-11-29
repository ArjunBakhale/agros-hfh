import asyncio
import os
from uuid import uuid4

import httpx
import pytest
from pydantic import ValidationError

from dialogue import respond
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


async def test_staging_bootstrap_rejects_dispatch_without_runtime_secrets():
    from unittest.mock import AsyncMock, Mock

    from livekit.agents import AgentServer, JobRequest

    from agent import entrypoint, register
    from settings import Startup

    server = Mock(spec=AgentServer)
    register(server, Startup(environment="staging", agent_mode="bootstrap"))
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
        Startup(environment="production", agent_mode="bootstrap")
    register(server, Startup(environment="staging"))
    server.rtc_session.assert_called_with(entrypoint, agent_name="agros-education")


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

    def handle(req: httpx.Request) -> httpx.Response:
        paths.append(req.url.path)
        return httpx.Response(
            200, json={"answer": "Synthetic equipment demonstration."}
        )

    api = Tools(config(), uuid4(), httpx.MockTransport(handle))

    async def classify(_: str) -> str:
        return intent

    try:
        answer, finished = await respond("synthetic input", classify, api)
        assert finished == (intent == "end")
        assert "invented free text" not in answer
        if intent in ("clinical", "invented free text", "follow-up"):
            assert paths[-1].endswith("/follow-up")
        if intent == "equipment-demo":
            assert paths == ["/v1/education/equipment-demo"]
    finally:
        await api.client.aclose()


async def test_unavailable_tool():
    async def classify(_: str) -> str:
        return "follow-up"

    api = Tools(config(), uuid4(), httpx.MockTransport(lambda _: httpx.Response(503)))
    try:
        assert "could not complete" in (await respond("fixture", classify, api))[0]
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

    async def classify(text: str) -> str:
        return {
            "synthetic program question": "program",
            "synthetic clinical question": "clinical",
            "synthetic goodbye": "end",
        }[text]

    try:
        await api.start()
        assert (
            "demonstration"
            in (await respond("synthetic program question", classify, api))[0]
        )
        await api.record_patient_interest()
        message, finished = await respond("synthetic clinical question", classify, api)
        assert "human follow-up" in message and not finished
        message, finished = await respond("synthetic goodbye", classify, api)
        assert "Goodbye" in message and finished
        await api.complete()
        await api.complete()
        async with httpx.AsyncClient() as web:
            async with asyncio.timeout(40):
                while True:
                    detail = await web.get(f"http://127.0.0.1:3000/calls/{call_id}")
                    assert detail.status_code == 200 and str(call_id) in detail.text
                    if "Worker processed" in detail.text:
                        break
                    await asyncio.sleep(1)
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
