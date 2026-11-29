#!/usr/bin/env python3
"""Prepare or bind one dedicated Twilio staging trunk after operator approval."""

import argparse
import json
import os
import re
import subprocess
import sys
from pathlib import Path


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("phase", choices=("trunk", "bind"))
    parser.add_argument("--apply", action="store_true")
    args = parser.parse_args()
    env = os.environ
    profile, account = env["TWILIO_PROFILE"], env["TWILIO_ACCOUNT_SID"]
    subprocess.run(
        ["bash", str(Path(__file__).with_name("check-twilio.sh"))], check=True
    )
    domain, host = env["TRUNK_DOMAIN"], env["LIVEKIT_SIP_HOST"]
    if not re.fullmatch(r"[a-z0-9-]+\.pstn\.twilio\.com", domain):
        sys.exit("Invalid staging termination domain")
    if not re.fullmatch(r"[a-z0-9.-]+\.sip\.livekit\.cloud", host):
        sys.exit("Use the project SIP hostname from the LiveKit dashboard")
    uri = f"sip:{host};transport=tls"

    def tw(command, *flags):
        result = subprocess.run(
            ["twilio", command, "--profile", profile, "-o", "json", *flags],
            capture_output=True,
            text=True,
        )
        if result.returncode:
            sys.exit(f"{command} failed. Inspect provider state before retrying.")
        # CLI 7 prints empty inventories to stderr and returns no JSON on stdout.
        if (
            command.endswith(":list")
            and not result.stdout.strip()
            and "No results" in result.stderr
        ):
            return []
        return json.loads(result.stdout)

    def one(response):
        if isinstance(response, list):
            if len(response) != 1:
                sys.exit("Expected a single Twilio resource")
            return response[0]
        return response

    trunks = "api:trunking:v1:trunks"
    name = "agros-staging"
    matches = [
        t
        for t in tw(trunks + ":list", "--no-limit")
        if t.get("domainName") == domain or t.get("friendlyName") == name
    ]
    if len(matches) > 1:
        sys.exit("Ambiguous trunk name or domain")
    if not matches:
        if args.phase == "bind":
            sys.exit("Prepare the staging trunk first")
        print("Create one secure Twilio trunk and one origination route")
        if not args.apply:
            return
        matches = [
            one(
                tw(
                    trunks + ":create",
                    "--friendly-name",
                    name,
                    "--domain-name",
                    domain,
                    "--secure",
                )
            )
        ]
    trunk = matches[0]
    if (
        trunk["friendlyName"] != name
        or trunk["domainName"] != domain
        or not trunk["secure"]
        or trunk["accountSid"] != account
        or trunk.get("disasterRecoveryUrl")
    ):
        sys.exit("Trunk configuration differs. Existing routing was preserved.")
    scope = ["--trunk-sid", trunk["sid"]]
    recording = one(tw(trunks + ":recording:fetch", *scope))
    if recording["mode"] != "do-not-record":
        sys.exit("Recording must be disabled in Twilio before proceeding")
    routes = tw(trunks + ":origination-urls:list", *scope, "--no-limit")
    if routes and (
        len(routes) != 1
        or not routes[0]["enabled"]
        or routes[0]["sipUrl"] != uri
        or routes[0]["priority"] != 1
        or routes[0]["weight"] != 1
    ):
        sys.exit("Unexpected origination route. Inspect before modifying any routing.")
    if args.phase == "trunk":
        if not routes and args.apply:
            one(
                tw(
                    trunks + ":origination-urls:create",
                    *scope,
                    "--friendly-name",
                    "livekit-staging",
                    "--sip-url",
                    uri,
                    "--priority",
                    "1",
                    "--weight",
                    "1",
                    "--enabled",
                )
            )
            routes = tw(trunks + ":origination-urls:list", *scope, "--no-limit")
            if (
                len(routes) != 1
                or not routes[0]["enabled"]
                or routes[0]["sipUrl"] != uri
            ):
                sys.exit("Could not verify origination route")
        print(
            "Origination route matches."
            if routes
            else "Origination route requires creation."
        )
        return
    if not routes:
        sys.exit("Missing origination route")
    # Binding an existing number can replace its current voice application.
    number = one(
        tw("api:core:incoming-phone-numbers:fetch", "--sid", env["NUMBER_SID"])
    )
    if number["accountSid"] != account or number["phoneNumber"] != env["TEST_DID"]:
        sys.exit("Test number identity mismatch")
    credentials = tw(trunks + ":credential-lists:list", *scope, "--no-limit")
    if len(credentials) != 1 or credentials[0]["sid"] != env["CREDENTIAL_LIST_SID"]:
        sys.exit("Attach the dedicated staging SIP credential list first")
    if tw(trunks + ":ip-access-control-lists:list", *scope, "--no-limit"):
        sys.exit("Unexpected termination IP access list")
    bindings = tw(trunks + ":phone-numbers:list", *scope, "--no-limit")
    if any(n["sid"] != number["sid"] for n in bindings):
        sys.exit("Unexpected numbers on this trunk")
    if number.get("trunkSid") == trunk["sid"] and bindings:
        print("Test number already bound to the expected trunk.")
        return
    if (
        bindings
        or number.get("trunkSid")
        or number.get("voiceApplicationSid")
        or number.get("voiceFallbackUrl")
        or number.get("voiceUrl")
        not in (None, "", "https://demo.twilio.com/welcome/voice/")
    ):
        sys.exit(
            "Existing number routing differs. Review it privately before rebinding."
        )
    print("Bind one verified, unused test number")
    if args.apply:
        tw(
            trunks + ":phone-numbers:create",
            *scope,
            "--phone-number-sid",
            number["sid"],
        )
        bindings = tw(trunks + ":phone-numbers:list", *scope, "--no-limit")
        if [n["sid"] for n in bindings] != [number["sid"]]:
            sys.exit("Binding unverified. Inspect before retrying.")
        print("Verified staging number binding.")


if __name__ == "__main__":
    main()
