#!/usr/bin/env python3
"""Reconcile the first staging worker and private link after spend approval."""

import argparse
import json
import os
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
AGENT = ROOT / "services/agent"


def run(*args, capture=False):
    return subprocess.run(
        args,
        check=True,
        stdout=subprocess.PIPE if capture else None,
        text=True,
        cwd=ROOT,
    ).stdout


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("step", choices=("worker", "link"))
    parser.add_argument(
        "--apply", action="store_true", help="perform the displayed create operation"
    )
    args = parser.parse_args()
    project = os.environ["LIVEKIT_PROJECT"]
    project_id = os.environ["LIVEKIT_PROJECT_ID"]
    account = os.environ["EXPECTED_AWS_ACCOUNT_ID"]
    region = os.environ.get("AWS_REGION", "us-east-1")
    agent_region = os.environ.get("LIVEKIT_REGION", "us-east")
    aws = ["aws", "--profile", os.environ["AWS_PROFILE"], "--region", region]
    identity = run(
        *aws,
        "sts",
        "get-caller-identity",
        "--query",
        "Account",
        "--output",
        "text",
        capture=True,
    ).strip()
    if identity != account:
        sys.exit("AWS account mismatch")
    projects = json.loads(run("lk", "project", "list", "--json", capture=True))
    if (
        sum(p["Name"] == project and p["ProjectId"] == project_id for p in projects)
        != 1
    ):
        sys.exit("LiveKit project mismatch")
    lk = ["lk", "--project", project]
    agents = json.loads(run(*lk, "agent", "list", "--json", capture=True)).get(
        "agents", []
    )
    expected_agent = os.environ.get("LIVEKIT_AGENT_ID")
    if agents or expected_agent:
        if not expected_agent or expected_agent not in {a["agentId"] for a in agents}:
            sys.exit(
                "Existing or missing deployment. Verify its ID in the project and set LIVEKIT_AGENT_ID before resuming."
            )
    if args.step == "worker":
        if expected_agent:
            run(*lk, "agent", "status", "--id", expected_agent)
            return
        if (AGENT / "livekit.toml").exists():
            sys.exit("Inspect the existing livekit.toml before creating a deployment.")
        print(
            f"Create one inactive staging worker in {project} / {agent_region}",
            flush=True,
        )
        if args.apply:
            run(
                *lk,
                "agent",
                "create",
                "--region",
                agent_region,
                "--secrets",
                "ENVIRONMENT=staging",
                "--secrets",
                "AGENT_MODE=bootstrap",
                str(AGENT),
            )
        return
    if not expected_agent:
        sys.exit("Register the bootstrap worker and set LIVEKIT_AGENT_ID first.")
    # Take the service from staging Terraform state, never from a pending endpoint request.
    service = run(
        "terraform",
        "-chdir=infrastructure/terraform/environments/staging",
        "output",
        "-raw",
        "endpoint_service_name",
        capture=True,
    ).strip()
    if not service.startswith(f"com.amazonaws.vpce.{region}.vpce-svc-"):
        sys.exit("Unexpected staging endpoint service name or region")
    service_id = service.rsplit(".", 1)[1]

    def describe(*args):
        return json.loads(run(*aws, *args, "--output", "json", capture=True))

    configs = describe(
        "ec2",
        "describe-vpc-endpoint-service-configurations",
        "--service-ids",
        service_id,
    )["ServiceConfigurations"]
    if (
        len(configs) != 1
        or configs[0]["ServiceName"] != service
        or not configs[0]["AcceptanceRequired"]
    ):
        sys.exit(
            "Staging endpoint service ownership or acceptance configuration differs"
        )
    principals = describe(
        "ec2", "describe-vpc-endpoint-service-permissions", "--service-id", service_id
    )["AllowedPrincipals"]
    if {p["Principal"] for p in principals} != {"arn:aws:iam::266092630715:root"}:
        sys.exit("Unexpected endpoint service allowlist")
    groups = describe(
        "elbv2", "describe-target-groups", "--names", "agros-staging-api"
    )["TargetGroups"]
    if (
        len(groups) != 1
        or groups[0]["LoadBalancerArns"] != configs[0]["NetworkLoadBalancerArns"]
    ):
        sys.exit("Staging API target group is not attached to the expected NLB")
    targets = describe(
        "elbv2",
        "describe-target-health",
        "--target-group-arn",
        groups[0]["TargetGroupArn"],
    )["TargetHealthDescriptions"]
    if not targets or any(t["TargetHealth"]["State"] != "healthy" for t in targets):
        sys.exit("Staging API targets must be healthy before creating a private link")
    listings = json.loads(
        run(*lk, "agent", "private-link", "list", "--json", capture=True)
    )
    links = [i["private_link"] for i in listings["items"]]
    matches = [
        link
        for link in links
        if link["name"] == "agros-api" or link.get("endpoint") == service
    ]
    if matches:
        if len(matches) != 1 or any(
            matches[0].get(k) != v
            for k, v in {
                "name": "agros-api",
                "endpoint": service,
                "region": agent_region,
                "port": 443,
            }.items()
        ):
            sys.exit("Private link configuration differs. Inspect before proceeding.")
        run(
            *lk,
            "agent",
            "private-link",
            "health-status",
            "--id",
            matches[0]["private_link_id"],
        )
        return
    print(
        f"Create one private link in {project} / {agent_region} to {service} port 443",
        flush=True,
    )
    if args.apply:
        run(
            *lk,
            "agent",
            "private-link",
            "create",
            "--name",
            "agros-api",
            "--region",
            agent_region,
            "--endpoint",
            service,
            "--cloud-region",
            region,
            "--port",
            "443",
        )


if __name__ == "__main__":
    main()
