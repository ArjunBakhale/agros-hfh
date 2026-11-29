import logging
import sys
from pathlib import Path
from uuid import uuid4

from aiobotocore.session import AioSession  # type: ignore[import-untyped]
from livekit.agents import (
    Agent,
    AgentServer,
    AgentSession,
    JobContext,
    ModelSettings,
    cli,
    inference,
    llm,
    room_io,
)
from livekit.plugins import aws, silero

from dialogue import GREETING, respond
from settings import Settings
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
        answer, finished = await respond(latest or "", self.classify, self.api)
        if finished and (speech := self.session.current_speech):
            speech.add_done_callback(lambda _: self.session.shutdown(drain=True))
        return answer


server = AgentServer()


@server.rtc_session(agent_name="agros-education")
async def entrypoint(ctx: JobContext) -> None:
    c = Settings()  # type: ignore[call-arg]
    tools = Tools(c, uuid4())

    async def cleanup() -> None:
        try:
            await tools.complete()
        finally:
            await tools.client.aclose()

    await tools.start()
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


if __name__ == "__main__":
    # SDK diagnostics can contain utterances, SIP identities and provider errors.
    logging.disable(logging.CRITICAL)
    if len(sys.argv) > 1 and sys.argv[1] in {"start", "dev", "console"}:
        Settings()  # type: ignore[call-arg]
    cli.run_app(server)
