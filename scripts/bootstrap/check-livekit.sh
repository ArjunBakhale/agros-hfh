#!/usr/bin/env bash
set -eu
command -v lk >/dev/null || { echo 'Install with brew install livekit-cli' >&2; exit 1; }
lk --version
: "${LIVEKIT_PROJECT:?Set LIVEKIT_PROJECT to the staging project alias after lk cloud auth}"
lk --project "$LIVEKIT_PROJECT" agent list >/dev/null
echo "Authenticated to LiveKit project: $LIVEKIT_PROJECT"
