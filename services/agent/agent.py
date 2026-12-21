import asyncio
import json
import logging
import sys
from pathlib import Path
from uuid import UUID, uuid4

from aiobotocore.session import AioSession  # type: ignore[import-untyped]
from livekit.agents import (
    Agent,
    AgentServer,
    AgentSession,
    JobContext,
    JobRequest,
    ModelSettings,
    cli,
    inference,
    llm,
    room_io,
)
from livekit.plugins import aws, silero

from dialogue import GREETING, CheckIn, respond
from outbound import EDUCATION_AGENT
from settings import Settings, Startup
from tools_api import Tools

PROMPT = (Path(__file__).parent / "prompts/classifier.txt").read_text()


def bedrock(config: Settings) -> llm.LLM:
    return aws.LLM(
        model=config.bedrock_model_id,
        region=config.aws_region,
        max_output_tokens=32,
        session=AioSession(profile="agros-bedrock")
        if config.environment in ("production", "staging")
        else None,
    )


class Educator(Agent):
    def __init__(self, tools: Tools, model: llm.LLM):
        super().__init__(instructions=PROMPT)
        self.api = tools
        self.classifier = model
        self.check_in = CheckIn()

    async def classify(self, text: str) -> str:
        ctx = llm.ChatContext()
        ctx.add_message(role="system", content=PROMPT)
        ctx.add_message(role="user", content=text)
        async with self.classifier.chat(chat_ctx=ctx) as stream:
            return (await stream.collect()).text.strip()

    async def on_enter(self) -> None:
        await self.session.say(GREETING)

    async def llm_node(
        self,
        chat_ctx: llm.ChatContext,
        tools: list[llm.Tool],
        model_settings: ModelSettings,
    ) -> str:
        # Both text input and microphone turns must pass through the approved reply boundary.
        latest = next(
            (m.text_content for m in reversed(chat_ctx.messages()) if m.role == "user"),
            "",
        )
        answer, finished = await respond(
            latest or "", self.classify, self.api, self.check_in
        )
        if finished and (speech := self.session.current_speech):
            speech.add_done_callback(lambda _: self.session.shutdown(drain=True))
        return answer


def patient_id_from_metadata(metadata: str) -> UUID | None:
    return metadata_id(metadata, "patientId")


def metadata_id(metadata: str, key: str) -> UUID | None:
    if not metadata:
        return None
    data = json.loads(metadata)
    if not isinstance(data, dict):
        raise ValueError("Job metadata must be a JSON object")
    if key not in data:
        return None
    identifier = data[key]
    if not isinstance(identifier, str):
        raise ValueError("Job identifier must be a UUID string")
    return UUID(identifier)


async def entrypoint(ctx: JobContext) -> None:
    c = Settings()  # type: ignore[call-arg]
    patient_id = patient_id_from_metadata(ctx.job.metadata)
    tools = Tools(c, metadata_id(ctx.job.metadata, "callId") or uuid4())

    async def cleanup() -> None:
        try:
            await tools.complete()
        finally:
            await tools.client.aclose()

    try:
        await tools.start(patient_id=patient_id)
    except Exception:
        await tools.client.aclose()
        raise
    ctx.add_shutdown_callback(cleanup)
    model = bedrock(c)
    session: AgentSession = AgentSession(
        stt=inference.STT(
            model=c.stt_model,
            language="en",
            extra_kwargs={"keyterm": c.stt_keyterms}
            if c.stt_model.startswith("deepgram/nova-3")
            else {},
        ),
        llm=model,
        tts=inference.TTS(model=c.tts_model, voice=c.tts_voice_id),
        vad=silero.VAD.load(),
        preemptive_generation=False,
    )
    await session.start(
        agent=Educator(tools, model),
        room=ctx.room,
        room_options=room_io.RoomOptions(delete_room_on_close=True),
        record=False,
    )


async def reject_bootstrap_job(request: JobRequest) -> None:
    await request.reject()


async def inactive_session(ctx: JobContext) -> None:
    raise RuntimeError("Bootstrap worker cannot start a session")


def register(server: AgentServer, startup: Startup) -> None:
    if startup.agent_mode == "bootstrap":
        server.rtc_session(
            inactive_session,
            agent_name="agros-bootstrap",
            on_request=reject_bootstrap_job,
        )
    else:
        server.rtc_session(entrypoint, agent_name=EDUCATION_AGENT)


async def verify_private_api(config: Settings) -> None:
    tools = Tools(config, uuid4())
    try:
        await tools.get_education_content("equipment-demo")
    finally:
        await tools.client.aclose()


def main() -> None:
    # SDK diagnostics can contain utterances, SIP identities and provider errors.
    logging.disable(logging.CRITICAL)
    server = AgentServer()
    if sys.argv[1:2] == ["download-files"]:
        server.rtc_session(entrypoint, agent_name=EDUCATION_AGENT)
    else:
        startup = Startup()  # type: ignore[call-arg]
        if startup.agent_mode == "active":
            config = Settings()  # type: ignore[call-arg]
            if sys.argv[1:2] == ["start"] and startup.environment in (
                "staging",
                "production",
            ):
                asyncio.run(verify_private_api(config))
        register(server, startup)
    cli.run_app(server)


if __name__ == "__main__":
    main()
