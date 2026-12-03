#!/usr/bin/env bash
set -euo pipefail
command -v twilio >/dev/null || { echo 'Install Twilio CLI, then twilio profiles:create' >&2; exit 1; }
twilio --version
: "${TWILIO_ACCOUNT_SID:?Set the account SID for the staging profile}"
profile_args=()
if [[ -n "${TWILIO_PROFILE:-}" ]]; then
  twilio profiles:list -o json | jq -e --arg p "$TWILIO_PROFILE" --arg sid "$TWILIO_ACCOUNT_SID" \
    '[.[] | select(.id==$p and .accountSid==$sid)] | length==1' >/dev/null || { echo 'Twilio profile/account mismatch' >&2; exit 1; }
  profile_args=(--profile "$TWILIO_PROFILE")
fi
# Standard project keys can inventory numbers without account-administration access.
twilio api:core:incoming-phone-numbers:list ${profile_args[@]+"${profile_args[@]}"} --account-sid "$TWILIO_ACCOUNT_SID" --limit 1 -o json >/dev/null
echo "Authenticated to Twilio account: $TWILIO_ACCOUNT_SID"
