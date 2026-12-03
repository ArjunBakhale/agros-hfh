#!/usr/bin/env python3
"""Reconcile LiveKit SIP definitions for an isolated staging project. Never dial."""

import argparse
import getpass
import ipaddress
import json
import os
import re
import subprocess
import sys


def reconcile(existing, expected, *, ignore=()):
    """Match the whole observable configuration, including routing restrictions."""
    matches = [row for row in existing if row.get("name") == expected["name"]]
    if len(matches) > 1:
        raise ValueError("Duplicate staging resource name")
    if not matches:
        return None
    observed = {
        k: v
        for k, v in matches[0].items()
        if k
        not in ("sipTrunkId", "sipDispatchRuleId", "createdAt", "updatedAt", *ignore)
    }
    desired = {k: v for k, v in expected.items() if k not in ignore}
    for fields in (desired, observed):
        for key in ("numbers", "allowedNumbers", "allowedAddresses", "trunkIds"):
            if key in fields:
                fields[key] = sorted(fields[key])
    if observed != desired:
        raise ValueError("Existing configuration differs: inspect " + expected["name"])
    return matches[0]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--apply", action="store_true")
    args = parser.parse_args()
    project = os.environ["LIVEKIT_PROJECT"]
    projects = json.loads(subprocess.check_output(["lk", "project", "list", "--json"]))
    if not any(
        p["Name"] == project and p["ProjectId"] == os.environ["LIVEKIT_PROJECT_ID"]
        for p in projects
    ):
        sys.exit("LiveKit project mismatch")
    did, caller = os.environ["TEST_DID"], os.environ["LAB_CALLER"]
    if did == caller or not all(
        re.fullmatch(r"\+[1-9]\d{6,14}", n) for n in (did, caller)
    ):
        sys.exit("Specify two separate approved E.164 test endpoints")
    cidrs = json.loads(os.environ["TWILIO_CIDRS_JSON"])
    if (
        not isinstance(cidrs, list)
        or not cidrs
        or any(ipaddress.ip_network(ip).prefixlen == 0 for ip in cidrs)
    ):
        sys.exit("Supply reviewed Twilio signaling CIDRs")
    host = os.environ["TRUNK_DOMAIN"]
    if not re.fullmatch(r"[a-z0-9-]+\.pstn\.twilio\.com", host):
        sys.exit("Expected a Twilio termination hostname")
    lk = ["lk", "--project", project, "sip"]

    def inventory(kind):
        response = json.loads(subprocess.check_output([*lk, kind, "list", "--json"]))
        return response.get("items", [])

    all_rows = {kind: inventory(kind) for kind in ("inbound", "outbound", "dispatch")}
    inbound = dict(
        name="agros-staging-in",
        numbers=[did],
        allowedNumbers=[caller],
        allowedAddresses=cidrs,
        mediaEncryption="SIP_MEDIA_ENCRYPT_REQUIRE",
    )
    outbound = dict(
        name="agros-staging-out",
        address=host,
        numbers=[did],
        authUsername=os.environ["SIP_USER"],
        transport="SIP_TRANSPORT_TLS",
        mediaEncryption="SIP_MEDIA_ENCRYPT_REQUIRE",
    )
    for row in all_rows["inbound"]:
        if row.get("name") != inbound["name"] and (
            not row.get("numbers") or did in row["numbers"]
        ):
            sys.exit("Another inbound trunk can accept the test number")
    current_in = reconcile(all_rows["inbound"], inbound)
    current_out = reconcile(all_rows["outbound"], outbound, ignore=("authPassword",))
    in_id = current_in["sipTrunkId"] if current_in else None
    rule = dict(
        name="agros-staging-education",
        trunkIds=[in_id],
        hidePhoneNumber=True,
        rule={"dispatchRuleCallee": {"roomPrefix": "demo-", "randomize": True}},
        roomConfig={"agents": [{"agentName": "agros-education"}]},
    )
    for row in all_rows["dispatch"]:
        if row.get("name") != rule["name"] and (
            not row.get("trunkIds") or in_id in row["trunkIds"]
        ):
            sys.exit("Existing dispatch rule overlaps the staging route")
    current_rule = reconcile(all_rows["dispatch"], rule)

    def create(kind, wrapper, definition):
        # The outbound password travels only over stdin. Vendor output can contain phone numbers.
        result = subprocess.run(
            [*lk, kind, "create", "-"],
            input=json.dumps({wrapper: definition}),
            text=True,
            capture_output=True,
        )
        if result.returncode:
            sys.exit(f"{kind} create failed. Inspect inventory before retrying.")

    for kind, current in (
        ("inbound", current_in),
        ("outbound", current_out),
        ("dispatch", current_rule),
    ):
        print(kind, "matches" if current else "requires creation")
    if not args.apply:
        return
    if not current_in:
        create("inbound", "trunk", inbound)
        saved = reconcile(inventory("inbound"), inbound)
        if not saved:
            sys.exit("Cannot verify created inbound trunk")
        rule["trunkIds"] = [saved["sipTrunkId"]]
    if not current_out:
        password = getpass.getpass("Twilio staging SIP password: ")
        if not password:
            sys.exit("Empty SIP password")
        create("outbound", "trunk", {**outbound, "authPassword": password})
    if not current_rule:
        create("dispatch", "dispatch_rule", rule)
    for kind, definition in (
        ("inbound", inbound),
        ("outbound", outbound),
        ("dispatch", rule),
    ):
        if not reconcile(
            inventory(kind),
            definition,
            ignore=("authPassword",) if kind == "outbound" else (),
        ):
            sys.exit(f"Missing {kind} after creation")
    print(
        "Verified staging SIP routes. Verify the write-only SIP password with the approved call."
    )


if __name__ == "__main__":
    main()
