from uuid import UUID

import httpx

from settings import Settings


class Tools:
    def __init__(
        self,
        config: Settings,
        call_id: UUID,
        transport: httpx.AsyncBaseTransport | None = None,
    ):
        self.call_path = f"/v1/calls/{call_id}"
        self.client = httpx.AsyncClient(
            base_url=str(config.api_internal_base_url),
            headers={
                "Authorization": "Bearer " + config.api_service_token.get_secret_value()
            },
            transport=transport,
            timeout=5,
            trust_env=False,
        )
        self.extensions = (
            {"sni_hostname": config.api_tls_server_name}
            if config.api_tls_server_name
            else {}
        )

    async def request(
        self, method: str, path: str, body: dict[str, str] | None = None
    ) -> httpx.Response:
        resp = await self.client.request(
            method, path, json=body, extensions=self.extensions
        )
        resp.raise_for_status()
        return resp

    async def start(self, patient_id: UUID | None = None) -> None:
        await self.request(
            "PUT", self.call_path, {"patientId": str(patient_id)} if patient_id else {}
        )

    async def complete(self) -> None:
        await self.request("POST", self.call_path + "/complete", {})

    async def get_education_content(self, topic: str) -> str:
        response = await self.request("GET", "/v1/education/" + topic)
        return str(response.json()["answer"])

    async def record_patient_interest(self) -> None:
        await self.request(
            "POST", self.call_path + "/interest", {"topic": "equipment-demo"}
        )

    async def record_health_signal(self, signal: str) -> None:
        await self.request("POST", self.call_path + "/signals", {"signal": signal})

    async def record_program_referral(
        self, program: str, signal: str, status: str = "recommended"
    ) -> None:
        await self.request(
            "POST",
            self.call_path + "/referrals",
            {"program": program, "signal": signal, "status": status},
        )

    async def record_unanswered_question(self, reason: str) -> None:
        await self.request("POST", self.call_path + "/questions", {"reason": reason})

    async def request_human_followup(self, reason: str) -> None:
        await self.request("POST", self.call_path + "/follow-up", {"reason": reason})
