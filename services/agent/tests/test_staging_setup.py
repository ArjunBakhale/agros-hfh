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


@pytest.mark.parametrize("already_bound,custom_url", [(True, False), (False, True)])
def test_twilio_binding_preserves_existing_routing(
    monkeypatch, already_bound, custom_url
):
    env = {
        "TWILIO_PROFILE": "lab",
        "TWILIO_ACCOUNT_SID": "AC_fixture",
        "TRUNK_DOMAIN": "fixture.pstn.twilio.com",
        "LIVEKIT_SIP_HOST": "fixture.sip.livekit.cloud",
        "TEST_DID": "+12025550100",
        "NUMBER_SID": "PN_test",
        "CREDENTIAL_LIST_SID": "CL_test",
    }
    for k, v in env.items():
        monkeypatch.setenv(k, v)
    responses = {
        "trunks:list": [
            {
                "accountSid": "AC_fixture",
                "friendlyName": "agros-staging",
                "secure": True,
                "sid": "TK_test",
                "domainName": env["TRUNK_DOMAIN"],
            }
        ],
        "recording:fetch": {"mode": "do-not-record"},
        "origination-urls:list": [
            {
                "enabled": True,
                "priority": 1,
                "weight": 1,
                "sipUrl": "sip:fixture.sip.livekit.cloud;transport=tls",
            }
        ],
        "incoming-phone-numbers:fetch": {
            "accountSid": "AC_fixture",
            "phoneNumber": env["TEST_DID"],
            "sid": "PN_test",
            "trunkSid": "TK_test" if already_bound else None,
            "voiceUrl": "https://existing.example.test/app" if custom_url else None,
        },
        "credential-lists:list": [{"sid": "CL_test"}],
        "ip-access-control-lists:list": [],
        "phone-numbers:list": [{"sid": "PN_test"}] if already_bound else [],
    }

    def read_only(cmd, **kwargs):
        if cmd[0] == "bash":
            assert cmd[1].endswith("check-twilio.sh")
            return subprocess.CompletedProcess(cmd, 0)
        assert cmd[0] == "twilio" and cmd[1].endswith((":list", ":fetch"))
        resource = ":".join(cmd[1].split(":")[-2:])
        return subprocess.CompletedProcess(cmd, 0, json.dumps(responses[resource]))

    monkeypatch.setattr(subprocess, "run", read_only)
    monkeypatch.setattr(sys, "argv", ["twilio-staging.py", "bind", "--apply"])
    if custom_url:
        with pytest.raises(SystemExit, match="Existing number routing"):
            runpy.run_path(str(SCRIPTS / "twilio-staging.py"), run_name="__main__")
    else:
        runpy.run_path(str(SCRIPTS / "twilio-staging.py"), run_name="__main__")
