# Release a synthetic proactive check-in to production

This is a one-call test with consenting staff, not patient traffic or automated outreach. Agros records the fixture's enrollment decision in its own database; it does not enroll anyone with a hospital or external provider. Do not make purchases, provision resources, migrate staging or production, deploy production, or place a paid test call without explicit approval for the relevant step.

## 1. Confirm accounts and approve spending

- Select separate staging and production AWS accounts, LiveKit projects and Twilio accounts/subaccounts. Use the [read-only preflight](../scripts/bootstrap/staging-preflight.sh) once the operator has authenticated AWS SSO, LiveKit and Twilio CLI profiles. In each account, set `AWS_PROFILE`, `EXPECTED_AWS_ACCOUNT_ID`, `AWS_REGION`, `LIVEKIT_PROJECT`, `LIVEKIT_PROJECT_ID`, `TWILIO_PROFILE` and `TWILIO_ACCOUNT_SID`; run `make staging-preflight`. Despite its name, this discovery script reads the explicit account and project, not Terraform state. Check DNS ownership, LiveKit region/AZ compatibility, scoped IAM access, Bedrock streaming entitlement and approved inference profile/ARNs. Keep invocation logging and provider recording/observability off.
- Check the existing resources and current rates before committing. A new two-AZ production stack is estimated at **$790–830/month idle** before tax: roughly $550 for one LiveKit Scale period plus PrivateLink, $110–115 for AWS networking, $100–110 for six Fargate tasks and Multi-AZ RDS, $25–55 for security, observability, backups and other AWS usage, and about $1.15 for a US Twilio DID. The AWS assumptions extend the [staging estimate](COSTS.md#staging-decision) using production's [two NAT gateways and Multi-AZ defaults](../infrastructure/terraform/environments/production/main.tf), [db.t4g.small](../infrastructure/terraform/modules/platform/storage.tf) and [two tasks per service](../scripts/deploy-ecs.sh). Add approximately $16/year if a new standard .com domain is needed, metered call and model usage, taxes and any Twilio prepaid balance. No separate one-time infrastructure fee is assumed. Staging is separately estimated at **$575–600 for a one-day rehearsal** including a full first LiveKit billing period, or $690–710 for an idle month. Confirm whether projects share any subscription cost; do not assume it. These estimates exceed the documented $30/month ceiling; get a revised written budget and a teardown/renewal decision first.
- Before merging, verify whether `STAGING_DEPLOY_ENABLED=true` in GitHub. A main push can trigger a staging migration and rollout. Disable that automation or secure approval for the run. Set up [protected GitHub Environments](DEPLOYMENT.md) and confirm production actually pauses for independent review before adding deployment credentials.

## 2. Approve staging rehearsal and production AWS provisioning

First rehearse [cloud setup](CLOUD_SETUP.md), including its staging migration and the synthetic call below, on the release SHA. Approve staging spending and migration separately and capture the rehearsal evidence before moving to production.

For first-time production, follow the [AWS bootstrap steps](CLOUD_SETUP.md#aws) in the production account for the encrypted state bucket and GitHub OIDC provider. Use a **production-only backend key**, not staging state. Review each saved plan before approving any apply. The inputs are `STATE_BUCKET`, region, two supported AZ IDs, public Route 53 zone ID, API/web domains, GitHub OIDC ARN, and exact approved Bedrock profile/model resource ARNs. Leave `services_enabled=false` for the initial plan.

```sh
export AWS_PROFILE=agros-production AWS_REGION=us-east-1 ENVIRONMENT=production
tf=infrastructure/terraform/environments/production
terraform -chdir="$tf" init -reconfigure -backend-config="bucket=$STATE_BUCKET" -backend-config=key=production/terraform.tfstate -backend-config="region=$AWS_REGION" -backend-config=use_lockfile=true
terraform -chdir="$tf" plan -out=production.tfplan
# Approved infrastructure provisioning only:
terraform -chdir="$tf" apply production.tfplan
```

Using a private operator shell attached to the migration security group, authorize DB-role/secret initialization, then run `ENVIRONMENT=production AWS_REGION=us-east-1 uv run scripts/bootstrap/prepare-db.py`. It needs RDS discovery, the managed master credential, write access to the application Secrets Manager values, and their KMS permissions. It creates DB roles and generates the application passwords/tokens; it does not run schema migrations. Do not export secret values to Terraform or GitHub.

In an authorized production operator shell on the reviewed SHA, run `export RELEASE_SHA=$(git rev-parse HEAD)` and `bash scripts/deploy-images.sh` to publish the three initial ECR digests. Record them in ignored production tfvars under `image_digests`, set `services_enabled=true`, then repeat the production plan/apply after review. The services start at zero. For the first rollout, explicitly approve the **production migration, fixture seed and AWS rollout** before running:

```sh
export MIGRATION_NETWORK_JSON=$(terraform -chdir="$tf" output -raw migration_network)
bash scripts/deploy-ecs.sh
aws ecs describe-services --cluster agros-production --services api worker web
```

Check the actual service revisions, API target health, seeded web status and queue health before linking LiveKit. For subsequent approved releases configure `AWS_DEPLOY_ROLE` from the Terraform `deployment_role` output, `AWS_REGION`, `MIGRATION_NETWORK_JSON`, `LIVEKIT_URL`, `LIVEKIT_AGENT_ID`, and environment secrets `LIVEKIT_API_KEY` / `LIVEKIT_API_SECRET`. The production reviewer approves the migration and both deployments on the reviewed main SHA: `gh workflow run deploy.yml --ref main -f environment=production`.

## 3. Approve the production agent and private link

In the verified production LiveKit project, approve one agent and one link. Run from the repository root using `lk` 2.20.1. Check the inventory first; reuse the exact ID if already created. Never use the staging bootstrap scripts to mutate production.

```sh
lk --project "$LIVEKIT_PROJECT" agent list
lk --project "$LIVEKIT_PROJECT" agent create --region "$LIVEKIT_REGION" --secrets ENVIRONMENT=production --secrets AGENT_MODE=bootstrap services/agent
service=$(terraform -chdir="$tf" output -raw endpoint_service_name)
lk --project "$LIVEKIT_PROJECT" agent private-link list
lk --project "$LIVEKIT_PROJECT" agent private-link create --name agros-api --region "$LIVEKIT_REGION" --endpoint "$service" --cloud-region "$AWS_REGION" --port 443
SERVICE_ID=${service##*.}
aws ec2 describe-vpc-endpoint-connections --filters "Name=service-id,Values=$SERVICE_ID"
# Only after matching the specific pending LiveKit request, region and expected owner:
aws ec2 accept-vpc-endpoint-connections --service-id "$SERVICE_ID" --vpc-endpoint-ids "$EXPECTED_ENDPOINT_ID"
lk --project "$LIVEKIT_PROJECT" agent private-link health-status --id "$PRIVATE_LINK_ID"
```

Follow [LiveKit activation](CLOUD_SETUP.md#livekit) with production values: protected runtime secrets file with `ENVIRONMENT=production`, `AGENT_MODE=active`, `AWS_REGION`, approved `BEDROCK_MODEL_ID`, `API_INTERNAL_BASE_URL=https://<generated-link-host>`, `API_TLS_SERVER_NAME=<production-api-domain>` and production `API_SERVICE_TOKEN`. If using the Terraform fallback, authorize one IAM access key for `agros-production-agent-bootstrap`, upload `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY` and `AWS_CONFIG_FILE=/etc/secrets/aws-config`, and mount a profile `agros-bedrock` using `credential_source=Environment` and the production `agros-production-bedrock` role ARN. Restrict local file modes and remove temporary secret files after upload.

```sh
lk --project "$LIVEKIT_PROJECT" agent update-secrets --id "$LIVEKIT_AGENT_ID" --secrets-file "$AGENT_SECRETS_FILE" --secret-mount "$AWS_CONFIG_MOUNT" services/agent
lk --project "$LIVEKIT_PROJECT" agent status --id "$LIVEKIT_AGENT_ID"
```

Wait for the active agent to register after the private API readiness check. Test a synthetic room before enabling telephony. Bootstrap mode rejects all jobs and can also suspend dispatch while investigating.

## 4. Approve production telephony

In the production Twilio console authorize or reuse one approved DID and one Elastic SIP trunk. Enable Secure Trunking, disable recording, configure the TLS termination domain and a dedicated attached Credential List, and limit Voice Geo Permissions to the approved test destination country. In the production LiveKit SIP console create an outbound trunk pointing to that termination domain with TLS, required SRTP, the single source DID, and its dedicated SIP username/password. The test needs only outbound service: do not enable broad inbound origination or a wildcard dispatch rule. If inbound is separately rehearsed, follow the same caller/DID/signaling restrictions as [secure staging telephony](../scripts/bootstrap/twilio-livekit.md), using production values and reviewed console actions. Keep SIDs, phone numbers and credentials out of release evidence.

## 5. Authorize one staff-only synthetic call

Set `LIVEKIT_URL`, `LIVEKIT_API_KEY` and `LIVEKIT_API_SECRET` from the verified project, `OUTBOUND_ID` from its TLS/SRTP outbound trunk, `TEST_DID` to the approved caller ID and `LAB_CALLER` to the E.164 number of the consenting staff endpoint. Use a private operator shell, not CI. Once the endpoint is ready and the call is authorized:

```sh
uv run --project services/agent --frozen python services/agent/outbound.py --call-approved
```

The command prints the opaque call ID before dialing once. The app dispatches the named educator after the SIP call answers and links it to `patient-001`. If confirmation times out, inspect carrier status and the LiveKit room `checkin-<call-id>` before considering a retry. Do not assume a failed command means no call was placed.

1. Answer, hear the check-in greeting, then say “I keep forgetting to take my medication.” Hear the medication-management education recommendation, explicitly say “Yes, sign me up,” hear confirmation, then say goodbye.
2. Open `https://<web-domain>/calls/<call-id>`. Verify `patient-001`, `medication-adherence`, `medication-management · medication-adherence · enrolled`, a completed call and **Worker processed**. API/outbox completion follows disconnect; check the queue and worker before retrying any operation.
3. Record the approved SHA, service revisions/digests, agent version, opaque call ID, worker result, and verification that neither vendor recording nor transcript retention was enabled. Do not publish audio, numbers or utterances. If the test fails, suspend dispatch, preserve sanitized evidence and follow [rollback](DEPLOYMENT.md#release-and-rollback) and [recovery](RUNBOOK.md).
