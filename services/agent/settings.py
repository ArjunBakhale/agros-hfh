from typing import Literal

from pydantic import Field, HttpUrl, SecretStr, model_validator
from pydantic_settings import BaseSettings


class Startup(BaseSettings):
    environment: Literal["local", "test", "staging", "production"]
    agent_mode: Literal["active", "bootstrap"] = "active"

    @model_validator(mode="after")
    def restrict_bootstrap(self) -> "Startup":
        if self.agent_mode == "bootstrap" and self.environment not in (
            "staging",
            "production",
        ):
            raise ValueError("Bootstrap mode is available only in hosted environments")
        return self


class Settings(Startup):
    bedrock_model_id: str = Field(min_length=1)
    aws_region: str = "us-east-1"
    api_internal_base_url: HttpUrl
    api_tls_server_name: str | None = None
    api_service_token: SecretStr = Field(min_length=32)
    stt_model: str = Field(default="deepgram/nova-3-medical", pattern=r"^deepgram/")
    tts_model: str = Field(
        default="cartesia/sonic-3.6-2026-08-27", pattern=r"^cartesia/"
    )
    tts_voice_id: str = Field(
        default="9626c31c-bec5-4cca-baa8-f8ba9e84c8bc", min_length=1
    )
    stt_keyterms: list[str] = [
        "dialysis",
        "hemodialysis",
        "peritoneal",
        "nephrologist",
        "fistula",
        "catheter",
    ]

    @model_validator(mode="after")
    def check_transport(self) -> "Settings":
        if (
            self.environment in ("staging", "production")
            and self.api_internal_base_url.scheme != "https"
        ):
            raise ValueError("Cloud API requires HTTPS")
        return self
