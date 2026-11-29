#!/usr/bin/env bash
set -eu
command -v twilio >/dev/null || { echo 'Install Twilio CLI, then twilio profiles:create' >&2; exit 1; }
twilio --version
: "${TWILIO_ACCOUNT_SID:?Set the account SID for the staging profile}"
twilio api:core:accounts:fetch --sid "$TWILIO_ACCOUNT_SID" --properties sid --output json >/dev/null
echo "Authenticated to Twilio account: $TWILIO_ACCOUNT_SID"
