#!/usr/bin/env bash
# Read-only. Only counts and operator-safe identifiers leave the provider CLIs.
set -euo pipefail
: "${AWS_PROFILE:?Set the staging SSO profile}" "${EXPECTED_AWS_ACCOUNT_ID:?Set the intended account}" "${LIVEKIT_PROJECT:?Set the staging alias}" "${LIVEKIT_PROJECT_ID:?Set the project ID from its dashboard}"
region=${AWS_REGION:-us-east-1}
aws_cmd=(aws --profile "$AWS_PROFILE" --region "$region" --no-cli-pager)
account=$("${aws_cmd[@]}" sts get-caller-identity --query Account --output text)
[[ "$account" == "$EXPECTED_AWS_ACCOUNT_ID" ]] || { echo 'AWS account mismatch' >&2; exit 1; }
# lk includes secrets in this command's JSON. Never emit or save the unfiltered result.
lk project list --json | jq -e --arg p "$LIVEKIT_PROJECT" --arg id "$LIVEKIT_PROJECT_ID" \
  '[.[]|select(.Name==$p and .ProjectId==$id)] | length==1' >/dev/null || { echo 'LiveKit project mismatch' >&2; exit 1; }
echo "Discovery for account $account, region $region and LiveKit project $LIVEKIT_PROJECT"
"${aws_cmd[@]}" ec2 describe-availability-zones --filters Name=state,Values=available --query 'AvailabilityZones[].ZoneId' --output text
"${aws_cmd[@]}" route53 list-hosted-zones --query 'HostedZones[?Config.PrivateZone==`false`].[Name,Id]' --output json
"${aws_cmd[@]}" bedrock list-inference-profiles --type-equals SYSTEM_DEFINED --query 'inferenceProfileSummaries[?inferenceProfileId==`us.amazon.nova-micro-v1:0`].[status,models[].modelArn]' --output json
provider="arn:aws:iam::$account:oidc-provider/token.actions.githubusercontent.com"
if message=$("${aws_cmd[@]}" iam get-open-id-connect-provider --open-id-connect-provider-arn "$provider" --query Url --output text 2>&1); then
  echo 'GitHub OIDC exists. Compare it with bootstrap state before planning.'
elif [[ "$message" == *'(NoSuchEntity)'* ]]; then
  echo 'GitHub OIDC absent. Bootstrap must create it.'
else
  echo 'GitHub OIDC discovery failed. Check the profile and its IAM read permission.' >&2; exit 1
fi
for group in 'agent' 'agent private-link' 'sip inbound' 'sip outbound' 'sip dispatch'; do
  read -ra args <<< "$group"
  count=$(lk --project "$LIVEKIT_PROJECT" "${args[@]}" list --json | jq '(.items // .agents // []) | length')
  echo "$group count: $count"
done
if [[ -z "${TWILIO_PROFILE:-}" || -z "${TWILIO_ACCOUNT_SID:-}" ]]; then
  echo 'Twilio inventory pending. Set TWILIO_PROFILE and TWILIO_ACCOUNT_SID after twilio profiles:create.' >&2
  exit 2
fi
bash scripts/bootstrap/check-twilio.sh
twilio api:trunking:v1:trunks:list --profile "$TWILIO_PROFILE" --limit 1000 -o json | jq -sr '"Twilio trunks (up to 1000): \(add // [] | length)"'
