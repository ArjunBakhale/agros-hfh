"""Use a local test CA to check the generated link host / certificate name split."""

import asyncio
import ssl
import subprocess
from pathlib import Path
from uuid import uuid4

import httpx
import pytest

from settings import Settings
from tools_api import Tools


async def test_private_link_certificate_name(tmp_path: Path):
    cert = tmp_path / "cert.pem"
    key = tmp_path / "key.pem"
    subprocess.run(
        [
            "openssl",
            "req",
            "-x509",
            "-newkey",
            "rsa:2048",
            "-nodes",
            "-days",
            "1",
            "-subj",
            "/CN=api.synthetic.test",
            "-addext",
            "subjectAltName=DNS:api.synthetic.test",
            "-keyout",
            str(key),
            "-out",
            str(cert),
        ],
        check=True,
        capture_output=True,
    )
    tls = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    tls.load_cert_chain(cert, key)

    async def health(reader: asyncio.StreamReader, writer: asyncio.StreamWriter):
        await reader.readuntil(b"\r\n\r\n")
        writer.write(
            b"HTTP/1.1 200 OK\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
        )
        await writer.drain()
        writer.close()

    async with await asyncio.start_server(health, "127.0.0.1", 0, ssl=tls) as server:
        port = server.sockets[0].getsockname()[1]
        for name in ("api.synthetic.test", "incorrect.synthetic.test"):
            config = Settings.model_validate(
                {
                    "environment": "staging",
                    "api_internal_base_url": f"https://127.0.0.1:{port}",
                    "api_tls_server_name": name,
                    "api_service_token": "x" * 32,
                    "bedrock_model_id": "fixture",
                }
            )
            transport = httpx.AsyncHTTPTransport(
                verify=ssl.create_default_context(cafile=str(cert))
            )
            tools = Tools(config, uuid4(), transport)
            try:
                if name == "api.synthetic.test":
                    assert (
                        await tools.request("GET", "/health/ready")
                    ).status_code == 200
                else:
                    with pytest.raises(httpx.ConnectError):
                        await tools.request("GET", "/health/ready")
            finally:
                await tools.client.aclose()
