"""Exercise paid setup paths against recorded-shape synthetic inventories."""

import json
import runpy
import subprocess
import sys
from pathlib import Path

import pytest

SCRIPTS = Path(__file__).resolve().parents[3] / "scripts/bootstrap"


@pytest.mark.parametrize("drift", [False, True])
def test_sip_rerun_never_changes_existing_route(monkeypatch, drift):
    env = {
        "LIVEKIT_PROJECT": "fixture",
        "LIVEKIT_PROJECT_ID": "p_test",
        "TEST_DID": "+12025550100",
        "LAB_CALLER": "+12025550101",
        "TWILIO_CIDRS_JSON": '["192.0.2.0/24"]',
        "TRUNK_DOMAIN": "fixture.pstn.twilio.com",
        "SIP_USER": "lab",
    }
    for name, value in env.items():
        monkeypatch.setenv(name, value)
    rows = {
        "inbound": [
            {
                "name": "agros-staging-in",
                "sipTrunkId": "ST_in",
                "numbers": [env["TEST_DID"]],
                "allowedNumbers": [env["LAB_CALLER"]],
                "allowedAddresses": ["192.0.2.0/24"],
                "mediaEncryption": "SIP_MEDIA_ENCRYPT_REQUIRE",
            }
        ],
        "outbound": [
            {
                "name": "agros-staging-out",
                "sipTrunkId": "ST_out",
                "address": env["TRUNK_DOMAIN"],
                "numbers": [env["TEST_DID"]],
                "authUsername": "lab",
                "authPassword": "redacted",
                "transport": "SIP_TRANSPORT_TLS",
                "mediaEncryption": "SIP_MEDIA_ENCRYPT_REQUIRE",
            }
        ],
        "dispatch": [
            {
                "name": "agros-staging-education",
                "sipDispatchRuleId": "SDR_test",
                "trunkIds": ["ST_in"],
                "hidePhoneNumber": True,
                "rule": {
                    "dispatchRuleCallee": {"roomPrefix": "demo-", "randomize": True}
                },
                "roomConfig": {"agents": [{"agentName": "agros-education"}]},
            }
        ],
    }
    if drift:
        rows["dispatch"][0]["trunkIds"] = []

    def inventory(cmd):
        if cmd[:3] == ["lk", "project", "list"]:
            return json.dumps([{"Name": "fixture", "ProjectId": "p_test"}])
        assert cmd[5:] == ["list", "--json"]
        return json.dumps({"items": rows[cmd[4]]})

    monkeypatch.setattr(subprocess, "check_output", inventory)
    monkeypatch.setattr(
        subprocess, "run", lambda *a, **k: pytest.fail("Unexpected cloud mutation")
    )
    monkeypatch.setattr(sys, "argv", ["sip-staging.py", "--apply"])
    if drift:
        with pytest.raises(ValueError, match="differs"):
            runpy.run_path(str(SCRIPTS / "sip-staging.py"), run_name="__main__")
    else:
        runpy.run_path(str(SCRIPTS / "sip-staging.py"), run_name="__main__")
