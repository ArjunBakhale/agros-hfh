# Under-$30 hosted check-in pilot

This is a separate, manually operated **synthetic-only** AWS account and LiveKit/Twilio project, not a replacement for staging or production. One consenting staff endpoint, one call at a time, and at most 30 connected minutes per month are planning limits. Do not provision, migrate, or dial until the owner has reviewed the PR and approved the relevant step. Do not use patient data.

A single Linux x86 EC2 host runs the self-hosted LiveKit worker, API, completion worker, PostgreSQL, and web status in Compose. Twilio SIP connects to LiveKit Cloud (Build); the agent makes outbound connections to LiveKit and Bedrock. The agent calls the API over an internal Docker bridge; PostgreSQL is on a different internal bridge. The completion worker publishes to a real encrypted SQS queue and processes the durable database outbox; failed SQS messages go to a DLQ. There are no NAT gateways, PrivateLink, load balancers, Fargate tasks, or RDS instances. Even the smallest RDS instance would add a separate database bill; PostgreSQL on encrypted EC2 storage keeps the required components within budget.

The instance has an ephemeral public IPv4 for outbound requests only and **zero inbound security-group rules**. Neither API nor PostgreSQL publishes a host port. Only the web status binds to host loopback, and an authorized operator reaches it through AWS Systems Manager Session Manager port forwarding. No SSH listener is reachable and no DNS name is purchased.

## Monthly estimates (USD, us-east-1)

Assumes a 31-day month, one existing or new US local Twilio DID kept for the month, US destinations, no paid vendor upgrades, and free LiveKit Build allowances available. The test window is two four-hour sessions (8 total instance hours, including setup and teardown) with the host **destroyed between windows**; the Budget, empty queues, and Twilio DID can remain. Prices are estimates before tax and are not spend controls.

| Item | Always on (744 hours) | Two test windows (8 hours total) |
|---|---:|---:|
| Linux on-demand `t3.small` (2 vCPU, 2 GiB) at $0.0208/hour, standard CPU credits | $15.48 | $0.17 |
| In-use EC2 public IPv4 at $0.005/hour; no retained EIP | $3.72 | $0.04 |
| 24 GiB encrypted gp3 at $0.08/GiB-month, deleted with host | $1.92 | $0.02 |
| Budget + action (one of first two), IAM, VPC, SSM standard sessions | $0.00 | $0.00 |
| SQS/DLQ (5s long poll, about 536,000 idle receives/month plus bounded calls; within 1M free requests if unused elsewhere) and Nova Micro classifier | $0.05 allowance | $0.05 allowance |
| LiveKit Build + STT/TTS (30 SIP minutes and about $1.13 of $2.50 included inference credit; self-hosted participant minutes count separately) | $0.00 | $0.00 |
| Twilio DID plus <=30 US test minutes at ~$0.01/min; check local rates and fees | $1.45 | $1.45 |
| Transfer, public image pulls, and pricing variance allowance | $3.00 | $3.00 |
| **Estimated total** | **$25.62/month** | **$4.73/month** |

Stopping instead of terminating retains the encrypted root disk at up to $1.92/month in place of the test-window storage estimate; no separate snapshots, paid metrics, or log exports are planned. Pricing references: [EC2](https://aws.amazon.com/ec2/pricing/on-demand/), [IPv4](https://aws.amazon.com/vpc/pricing/), [EBS](https://aws.amazon.com/ebs/pricing/), [SQS](https://aws.amazon.com/sqs/pricing/), [Budgets](https://aws.amazon.com/aws-cost-management/aws-budgets/pricing/), [LiveKit](https://livekit.com/pricing.md), and [Twilio SIP](https://www.twilio.com/en-us/sip-trunking/pricing/us). A Twilio balance top-up, taxes or other vendor/account usage may increase actual charges. Do not accept unexpected minimums, exhausted credits or automatic upgrades; stop and re-estimate first.

## What the $30 budget does

The account-level AWS cost budget sends actual alerts at 50% and 100%, a forecast alert at 80%, and automatically attaches a deny policy to the dedicated provisioning role when reported actual spend reaches $30. Credits and refunds do not mask this threshold. The policy denies requests outside a narrow read/cleanup allowlist and blocks that role from removing the deny attachment on itself. Its execution role can only attach or detach the specific policy on the named provisioner. Use that dedicated role for **all** billable pilot changes; other roles must not grant routine provisioning or the ability to switch into an alternate administrator role. Keep a separate, MFA-protected billing/bootstrap principal for action maintenance and recovery only.

**This is not a hard cap.** AWS billing and action evaluation lag. The policy neither stops an existing host nor limits the runtime role, provider charges, other roles, existing commitments, or Twilio and LiveKit usage. Set vendor alerts/restrictions, keep a named operator watching spend, and stop or terminate manually at the end of each window or immediately if actual or forecast spend diverges. Before relying on the action, verify its status and notification delivery in [AWS Budgets](https://console.aws.amazon.com/billing/home#/budgets), and use IAM policy simulation on the dedicated role/policy to check denial of creation and continued access to stop/read operations. Do not force a spend threshold or provision a paid test resource to exercise the policy.

## Approval-gated runbook

1. **Confirm inputs without provisioning.** Identify the dedicated AWS account/region and one AZ, monitored email, existing dedicated pathless IAM provisioner role, and separate operator identity for SSM. Verify the Bedrock streaming profile and exact required destination model/profile ARNs. Confirm LiveKit Build allowances, vendor retention settings, an isolated Twilio account/subaccount, a consenting staff endpoint and rate/top-up. Verify the Terraform caller against the account. Use Terraform 1.13.5 and AWS CLI v2. On the operator workstation:

   ```sh
   export AWS_PROFILE=agros-pilot-budget-admin AWS_REGION=us-east-1
   aws sts get-caller-identity
   tf=infrastructure/terraform/environments/low-cost
   # Use absolute paths on an encrypted operator filesystem, with appropriate access controls and backups.
   terraform -chdir="$tf" init -backend-config="path=$PILOT_STATE"
   terraform -chdir="$tf" plan -var-file="$PILOT_TFVARS" -var=enable_host=false -out="$PILOT_GUARDRAILS_PLAN"
   ```

   The mode-0600 tfvars file needs `account_id`, `budget_email`, `provisioner_role_name`, optional `az`, and `bedrock_resources`. No vendor keys or DB credentials belong in Terraform or Git. Use the same protected state, with one operator at a time; never use production or staging state.

2. **Approve guardrails before compute.** Have the billing/bootstrap principal apply the reviewed no-host plan: `terraform -chdir="$tf" apply "$PILOT_GUARDRAILS_PLAN"`. Check the $30 action and alerts before using the host provisioner. Give a separate, tightly scoped, MFA-protected operator `ssm:StartSession` on this pilot instance and only approved session documents, plus session termination/resume for their own sessions. Do not grant arbitrary remote-host forwarding.

3. **Approve the test window and host.** Switch to the named provisioner profile (`AWS_PROFILE=agros-pilot-provisioner`), recheck identity and run:

   ```sh
   terraform -chdir="$tf" plan -var-file="$PILOT_TFVARS" -var=enable_host=true -out="$PILOT_HOST_PLAN"
   terraform -chdir="$tf" apply "$PILOT_HOST_PLAN"
   instance=$(terraform -chdir="$tf" output -raw instance_id)
   terraform -chdir="$tf" output -raw queue_url
   AWS_PROFILE=agros-pilot-operator aws ssm start-session --target "$instance"
   ```

   Verify the instance's security group has no ingress, IMDSv2 is required, and the boot disk is encrypted. On that session, install Docker on Amazon Linux 2023 with `sudo dnf install -y docker git` and `sudo systemctl enable --now docker`. Install a verified Docker Compose plugin >=2.33.1 for `gw_priority`. Do not install a public SSH key or enable a remote Docker socket. Check out the reviewed SHA via approved read-only repository access; remove any temporary credentials. Build serially (if necessary use temporary swap on the encrypted disk, or prebuild the same SHA on a trusted x86 workstation); check memory/disk headroom before testing, not by selecting a bigger instance without approval.

   The latest AMI is used for new hosts only. Patch running hosts in place. To take a new AMI, explicitly approve a teardown and fresh launch after saving sanitized evidence; replacement deletes the synthetic database on the root disk.

   On the host, create a protected env file outside the checkout using a private editor, e.g. `sudo install -m 0600 /dev/null /etc/agros-pilot.env` for a new install only. Set `POSTGRES_PASSWORD`, `MIGRATION_DB_PASSWORD`, `API_DB_PASSWORD`, `WORKER_DB_PASSWORD`, `API_SERVICE_TOKEN`, and `WEB_READ_TOKEN` to **distinct** values from `openssl rand -hex 32` (hex avoids URL escaping). Set `QUEUE_URL` from Terraform, `BEDROCK_MODEL_ID` to the approved profile, and `LIVEKIT_URL`, `LIVEKIT_API_KEY` and `LIVEKIT_API_SECRET` to the dedicated project credentials. Use no static AWS access keys: the instance role supplies short-lived credentials. Keep recordings and agent observability off. Do not paste credential files or error output with numbers into tickets.

   ```sh
   pilot() { sudo docker compose --env-file /etc/agros-pilot.env -f infrastructure/low-cost/compose.yaml "$@"; }
   pilot config --quiet
   COMPOSE_PARALLEL_LIMIT=1 sudo --preserve-env=COMPOSE_PARALLEL_LIMIT docker compose --env-file /etc/agros-pilot.env -f infrastructure/low-cost/compose.yaml build api worker web agent
   pilot up -d --wait db
   ```

4. **Approve migration on this pilot only.** Starting the DB initializes three scoped Postgres logins on an empty volume; it does not apply the schema. Apply migrations/grants and seed only after sign-off:

   ```sh
   pilot run --rm migrate
   pilot up -d --wait api worker web agent
   ```

   Verify healthy API and worker, agent registration as `agros-education` in the dedicated project, and no public host ports. From the operator workstation open only the web status (HTTPS on the SSM transport, HTTP on loopback):

   ```sh
   AWS_PROFILE=agros-pilot-operator aws ssm start-session --target "$instance" --document-name AWS-StartPortForwardingSession --parameters '{"portNumber":["3000"],"localPortNumber":["13000"]}'
   ```

   Check `http://127.0.0.1:13000`. Do not enable port forwarding to 8080/5432 or publish those ports. Prefer restricting the operator's document permissions to a reviewed session document with port 3000 fixed if they should have dashboard-only access; provisioning/maintenance shell access is administrator-equivalent.

5. **Approve telephony and one call.** Reuse an approved DID or buy one only after cost approval. Follow [production acceptance steps 4–5](PRODUCTION_CHECKIN.md#4-approve-production-telephony) using **pilot** projects and IDs. Create only the secure outbound TLS/SRTP trunk; keep recording off and restrict destination countries. Run the exact existing outbound command from the operator workstation with the consenting staff number and validate the same patient fixture, enrollment and **Worker processed** on the SSM-tunneled web page. Check the DB outbox before considering any retry and record only sanitized results. The pilot does not enroll anyone with an external provider.

6. **Drain and teardown on schedule.** Stop new dispatch, wait for completion processing, record sanitized evidence, then run `pilot down` before stopping. The emergency stop is `aws ec2 stop-instances --instance-ids "$instance"` under the authorized role; EBS remains billable. To remove the host/root disk, review a fresh `terraform -chdir="$tf" plan -var-file="$PILOT_TFVARS" -var=enable_host=false -out="$PILOT_HOST_PLAN"` then `terraform -chdir="$tf" apply "$PILOT_HOST_PLAN"`. Keep other inputs unchanged and confirm the plan removes the host without changing the budget or action. The provisioner's underlying IAM permissions must allow Budget/action/tag reads, EC2 refresh and termination; the budget freeze does not grant these permissions, but does not block them. Verify no host, root disk or public IPv4 remains; this intentionally deletes the synthetic database. Verify budget and queue state, revoke credentials if no longer needed, and release the DID separately if done. Use the budget-admin identity to remove the guardrails only after confirming no ongoing pilot spend.

## Security and reliability tradeoffs versus production

| Production control | Pilot tradeoff and compensating control |
|---|---|
| LiveKit Cloud agent reaches API over AWS PrivateLink and a private TLS NLB | Self-hosted worker uses outbound TLS/WebRTC to LiveKit Cloud; API transport and PostgreSQL are plaintext **inside** isolated host-local bridges, not exposed or published. Agent and worker have a separate outbound bridge. Same-host/root compromise can observe traffic. |
| Private subnets behind NAT and restricted load balancer ingress | One ephemeral public IPv4 on an internet-routed subnet, zero inbound rules, and limited egress ports for HTTPS, LiveKit RTC, and HTTP (Debian package mirrors used during image builds). Egress destination IPs are broad because vendor addresses change. APT verifies signed metadata and packages, but HTTP does not encrypt the request or prevent network interference. No public ALB, WAF, SSH, or DNS. Operator access uses authenticated SSM; session-owner IAM and workstation hygiene matter. |
| Public status proxy with HTTPS; separate API read/write credentials | Web stays on loopback and is reached via SSM; it has no in-app login. Use MFA and least-privilege Session Manager access. Read/write API tokens remain separate. Host admins and Docker admins can read traffic and credentials; loopback is not isolation from the host. |
| Per-service ECS roles, separate tasks, managed secret injection | Single shared EC2 instance role provides SSM and tightly scoped SQS/Bedrock access. IMDSv2 hop limit two permits the agent/worker containers to obtain it, weakening privilege separation compared with ECS task roles. A container with sufficient network/host access may retrieve the role. Mode-0600 env file is not Secrets Manager; authorized Docker/host users can read runtime env, and rotation is manual. |
| Multi-AZ RDS, redundant tasks and managed backups/retention | One AZ, host, and encrypted EBS root disk; no managed backups, replication, PITR, failover, or independent fault domains. Database roles still separate migration, API and worker; patch OS, containers and PostgreSQL manually. Disk loss or teardown deletes DB/outbox state. Standard CPU credits cap sustained compute, and RAM/disk sizing is unproven on the host. |
| KMS-encrypted SQS, CloudWatch dashboards/alarms/logs, centrally protected audit/retention | SQS-managed encryption and short DLQ retention; container logs rotate locally, no centralized monitoring/alarms or independent tamper resistance. Operator watches queue, application and spend; host loss removes local evidence. |
| Scale plan and full legal/security review before real traffic | Build has quotas, no PrivateLink and no assumption of BAA, residency, support, or retention guarantees. Audio still crosses Twilio, LiveKit and its inference subprocessors; text reaches Bedrock. Keep observability, recording and invocation logging off. PSTN and carrier metadata retention still apply. No real patients or PHI. |
| Independent protected releases and shared platform infrastructure | Manual release/migration and teardown on a named SHA; one operator at a time and protected local Terraform state, no automated drift remediation. Budget deny affects the entire selected role in the account after evaluation; use it only for this pilot so unrelated teardown or deployments are not disrupted. |
