# From empty accounts to staging

Start with the [staging cost and decision package](COSTS.md#staging-decision). Run from the repository root. Commands that create resources below are an operator-run, billable procedure. Keep synthetic data in staging throughout. The defaults pair AWS us-east-1 with LiveKit us-east.

## AWS

1. **MANUAL LEGAL/ACCOUNT STEP** — Secure the root account with MFA and recovery controls. Establish IAM Identity Center access, a billing owner, and a designated privacy/security approver. Prefer separate AWS Organizations member accounts for staging and production. One non-production account is sufficient now. Later bootstrap a separate production account with its own remote state, secrets, database and deployment identity. Never promote staging records.
2. **MANUAL LEGAL/ACCOUNT STEP** — Review and execute the BAA through AWS Artifact for each covered account. Confirm current HIPAA eligibility for each service and the exact Bedrock model, region and inference profile. Agree a budget and set billing notifications before deployment. Confirm the address can receive alerts. Select a DNS domain under your control. [AWS Artifact](https://aws.amazon.com/artifact/faq/) · [AWS HIPAA eligible services](https://aws.amazon.com/compliance/hipaa-eligible-services-reference/)
3. **AUTOMATABLE TECHNICAL STEP** — Install AWS CLI v2 and Terraform 1.13.5. On macOS use `brew install awscli` and HashiCorp's signed Terraform distribution. Configure a scoped operator profile with `aws configure sso --profile agros-staging`, then run the following. Inspect the account before continuing. Model discovery lists candidates. Validate entitlement and residency before selecting a specific text/streaming model. The code has no automatic Bedrock model fallback.

   ```sh
   export AWS_PROFILE=agros-staging AWS_REGION=us-east-1 ENVIRONMENT=staging
   aws sso login --profile "$AWS_PROFILE"
   scripts/bootstrap/check-aws.sh
   aws sts get-caller-identity
   aws bedrock list-foundation-models --by-output-modality TEXT --region "$AWS_REGION"
   aws bedrock list-inference-profiles --region "$AWS_REGION"
   aws bedrock get-model-invocation-logging-configuration --region "$AWS_REGION"
   aws ec2 describe-availability-zones --query 'AvailabilityZones[].[ZoneId,ZoneName,State]'
   ```

   For the first synthetic classification test, the recommended candidate is `BEDROCK_MODEL_ID=us.amazon.nova-micro-v1:0`. On 2026-11-29 the staging discovery calls in `us-east-1` listed an active profile and a streaming-capable text model. The profile listed destinations in `us-east-1`, `us-east-2`, and `us-west-2`. Recheck the profile and its destinations before authorizing inference. Model invocation, cost per call, and classifier accuracy still need a synthetic test. Selecting this profile is an explicit operator decision.

4. **AUTOMATABLE TECHNICAL STEP** — Set `STATE_BUCKET` to a globally unique account-specific name. Bootstrap creates the versioned encrypted state bucket and GitHub OIDC provider. If the provider already exists, import it first using its IAM ARN. For a new delegated DNS zone add `-var=new_dns_zone=<subdomain-you-control>` to bootstrap operations. Delegate the returned name servers at your DNS registrar/parent zone. Otherwise use your existing public Route 53 hosted-zone ID.

   ```sh
   boot=infrastructure/terraform/bootstrap
   tf=infrastructure/terraform/environments/staging
   export TF_VAR_state_bucket="$STATE_BUCKET"
   terraform -chdir="$boot" init
   terraform -chdir="$boot" plan -out=bootstrap.tfplan
   terraform -chdir="$boot" apply bootstrap.tfplan
   export TF_VAR_github_oidc_arn=$(terraform -chdir="$boot" output -raw github_oidc_arn)
   ```

   Transfer bootstrap state into that bucket on the first run. Keep the local bootstrap backend override for later operations and recreate it on a new operator machine. Restrict access to the bucket to infrastructure operators. Local plans and state are sensitive.

   ```sh
   printf 'terraform {\n backend "s3" {}\n}\n' > "$boot/backend_override.tf"
   terraform -chdir="$boot" init -migrate-state -backend-config="bucket=$STATE_BUCKET" -backend-config="key=bootstrap/terraform.tfstate" -backend-config="region=$AWS_REGION" -backend-config=use_lockfile=true
   terraform -chdir="$tf" init -reconfigure -backend-config="bucket=$STATE_BUCKET" -backend-config="key=staging/terraform.tfstate" -backend-config="region=$AWS_REGION" -backend-config=use_lockfile=true
   ```

5. **AUTOMATABLE TECHNICAL STEP** — Create an ignored `terraform.tfvars` in the staging root with `az_ids` (include `use1-az1` and a second available ID), `zone_id`, `api_domain`, `web_domain`, and `bedrock_resources` (exact approved model/profile and required destination model ARNs). Persist `github_oidc_arn` there if you prefer. Terraform obtains the public ACM certificate via DNS and creates split-horizon DNS for the internal API. Its public DNS validation record carries no API route. Leave `services_enabled=false` for the first pass. Read the plan for RDS, NAT, ALBs/NLB, WAF and ongoing charges. Only apply the reviewed staging plan after spending is authorized.

   ```sh
   terraform -chdir="$tf" plan -out=staging.tfplan
   terraform -chdir="$tf" apply staging.tfplan
   ```

6. **AUTOMATABLE TECHNICAL STEP** — Initialize secret *values* outside Terraform. Use an authorized host in a private app subnet with the migration security group, for example a temporary VPC CloudShell environment. Obtain subnet/security group IDs using `terraform -chdir="$tf" output -raw migration_network`. In that private shell check out this commit, install uv, confirm account/region and run `ENVIRONMENT=staging AWS_REGION=us-east-1 uv run scripts/bootstrap/prepare-db.py`. The operator needs RDS DescribeDBInstances, access to the managed master secret, creation of versions for the five application secrets, and their KMS permissions. The script connects with verified TLS, creates three database roles and initializes random token/password values. It reuses existing secret versions. Use rotation procedures for changed credentials. Remove the temporary private shell after use.
7. **AUTOMATABLE TECHNICAL STEP** — Build and publish first images using a trusted operator identity. Set `RELEASE_SHA=$(git rev-parse HEAD)` and export it. Run `bash scripts/deploy-images.sh`. Record each ECR digest by repository in `image_digests = { api = "sha256:…", web = "sha256:…", worker = "sha256:…" }`. Set `services_enabled=true`, plan again, review and apply. Terraform creates task revisions and initially zero running tasks. Set `MIGRATION_NETWORK_JSON=$(terraform -chdir="$tf" output -raw migration_network)`, export it, then run `bash scripts/deploy-ecs.sh`. It migrates, grants runtime privileges, seeds the fixture, rolls services and verifies the deployed revisions. Open the staging web status and calls pages. The public web surface must contain only fixture records.
8. **MANUAL LEGAL/ACCOUNT STEP** — Assign GitHub admins and production release reviewers. Configure both Environments and their main-only deployment restrictions as described in [deployment](DEPLOYMENT.md). Enable staging automation only after the first end-to-end test. Do not store AWS access keys in GitHub.

## LiveKit

1. **MANUAL LEGAL/ACCOUNT STEP** — Create a Cloud organization and separate staging project. Obtain vendor confirmation on HIPAA/BAA scope for managed agents, SIP, Inference, Deepgram and Cartesia subprocessors, regions, operational logs and Private Links availability. Execute agreements before considering PHI and confirm billing before creating an agent or link.
2. **AUTOMATABLE TECHNICAL STEP** — Install the checked CLI (`lk` 2.20.1; `brew install livekit-cli` installs the current version). Run `lk cloud auth`, choose staging, and set `LIVEKIT_PROJECT` to its local alias. Run `scripts/bootstrap/check-livekit.sh`. In project settings turn **Agent observability off**. Verify inference is available for the configured region and the model IDs in .env.example. The Python agent constructs `inference.STT` and `inference.TTS` using LiveKit project credentials. The classifier uses AWS credentials.
3. **AUTOMATABLE TECHNICAL STEP** — After staging spend approval, deploy the existing worker in bootstrap mode. This mode rejects dispatch before any room, tool or model access and requires only LiveKit-managed credentials. Use the entity IDs from the approved rollout. The preflight prints counts and omits credentials. Its exit code 2 means Twilio is still unconfigured when it reports that message. The staging scripts validate the local alias against the immutable LiveKit project ID. Use one operator at a time for initial provisioning.

   ```sh
   export AWS_PROFILE=agros-staging AWS_REGION=us-east-1 LIVEKIT_REGION=us-east
   # Export EXPECTED_AWS_ACCOUNT_ID, LIVEKIT_PROJECT, LIVEKIT_PROJECT_ID, TWILIO_PROFILE and TWILIO_ACCOUNT_SID.
   make staging-preflight
   python3 scripts/bootstrap/livekit-staging.py worker
   python3 scripts/bootstrap/livekit-staging.py worker --apply
   # Export LIVEKIT_AGENT_ID from the returned deployment. Reuse it after interruptions.
   lk --project "$LIVEKIT_PROJECT" agent status --id "$LIVEKIT_AGENT_ID"
   python3 scripts/bootstrap/livekit-staging.py link
   python3 scripts/bootstrap/livekit-staging.py link --apply
   lk --project "$LIVEKIT_PROJECT" agent private-link list --json
   tf=infrastructure/terraform/environments/staging
   service=$(terraform -chdir="$tf" output -raw endpoint_service_name)
   SERVICE_ID=${service##*.}
   aws ec2 describe-vpc-endpoint-connections --filters "Name=service-id,Values=$SERVICE_ID" --query 'VpcEndpointConnections[].[VpcEndpointId,VpcEndpointOwner,VpcEndpointState,CreationTimestamp]'
   ```

   **MANUAL LEGAL/ACCOUNT STEP** — Match the endpoint to this specific pending LiveKit request, selected service, region, creation time, and owner account `266092630715`. Obtain the service ID from the service name's final component. Stop if the request is ambiguous. Explicitly approve the matched endpoint with `aws ec2 accept-vpc-endpoint-connections --service-id "$SERVICE_ID" --vpc-endpoint-ids "$EXPECTED_ENDPOINT_ID"`. Wait for a healthy link and copy its generated hostname. AWS allowlists only `arn:aws:iam::266092630715:root`. [LiveKit PrivateLink setup](https://docs.livekit.io/deploy/agents/private-links/aws/)

4. **AUTOMATABLE TECHNICAL STEP** — Prepare an ephemeral mode-0600 secrets file **outside the checkout** with `ENVIRONMENT=staging`, `AGENT_MODE=active`, `AWS_REGION`, `BEDROCK_MODEL_ID`, `API_INTERNAL_BASE_URL=https://<generated-link-host>`, `API_TLS_SERVER_NAME=<api_domain>`, and the AWS Secrets Manager api-token as `API_SERVICE_TOKEN`. Set voice/model overrides as needed. The link hostname supplies routing and the API domain supplies the verified TLS server name. Certificate verification stays enabled.
5. **MANUAL LEGAL/ACCOUNT STEP** — Authorize issuance of a single key for `agros-staging-agent-bootstrap` if no supported workload identity is available. Use an approved secrets workstation. Populate `AWS_ACCESS_KEY_ID` and `AWS_SECRET_ACCESS_KEY` only in the upload to LiveKit agent secrets. Keep no long-lived file. That IAM user only assumes `agros-staging-bedrock`. Create a separate file named `aws-config` outside the checkout and add `AWS_CONFIG_FILE=/etc/secrets/aws-config` to the upload. Its content is:

   ```ini
   [profile agros-bedrock]
   role_arn = arn:aws:iam::<staging-account>:role/agros-staging-bedrock
   credential_source = Environment
   region = us-east-1
   ```

6. **AUTOMATABLE TECHNICAL STEP** — Activate the same agent after confirming link health. Set `AWS_CONFIG_MOUNT` to the absolute path of the file named `aws-config`. Updating secrets restarts the agent. The active staging process verifies the TLS certificate, API token and seeded education topic before registering for calls. Wait for a healthy deployment, then test one synthetic LiveKit room before binding telephony. Keep the staging and production projects and agent IDs distinct.

   ```sh
   lk --project "$LIVEKIT_PROJECT" agent update-secrets --id "$LIVEKIT_AGENT_ID" --secrets-file "$AGENT_SECRETS_FILE" --secret-mount "$AWS_CONFIG_MOUNT" services/agent
   lk --project "$LIVEKIT_PROJECT" agent status --id "$LIVEKIT_AGENT_ID"
   ```

   Remove temporary secret files after upload. A failed readiness check leaves the agent unavailable for calls. Correct the private endpoint, certificate name, token or database seed, then restart. To suspend new staging jobs while investigating, set `AGENT_MODE=bootstrap` with `lk agent update-secrets` on that same agent. Future code releases use `lk agent deploy`.

## Twilio

1. **MANUAL LEGAL/ACCOUNT STEP** — Select a dedicated account or subaccount, MFA and limited operator access. Confirm Elastic SIP Trunking eligibility, execute the appropriate BAA, request applicable account controls and review call detail retention. Restrict allowed calling destinations and agree a test budget. Purchase or assign one test number manually. Never import a patient list.
2. **AUTOMATABLE TECHNICAL STEP** — Run `twilio profiles:create`, choose the test account, set `TWILIO_ACCOUNT_SID`, then run `scripts/bootstrap/check-twilio.sh`. Configure secure origination and termination, restricted inbound/outbound trunks and isolated dispatch following the [telephony bootstrap](../scripts/bootstrap/twilio-livekit.md).
3. **MANUAL LEGAL/ACCOUNT STEP** — Authorize one inbound and one outbound call using consenting staff test endpoints and a synthetic script. Verify greeting, answer, escalation, disconnection, internal call outcome, worker completion, and absence of session recording. Obtain separate clinical, privacy and operations sign-off before any real patient traffic.
