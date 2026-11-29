#!/usr/bin/env bash
set -u
missing=0
for cmd in node pnpm uv docker python3; do
 if command -v "$cmd" >/dev/null; then "$cmd" --version; else echo "Install $cmd (docs/LOCAL_DEVELOPMENT.md)" >&2; missing=1; fi
done
docker compose version && docker info --format 'Docker server {{.ServerVersion}}' || missing=1
for cmd in terraform aws lk twilio; do command -v "$cmd" >/dev/null || echo "$cmd unavailable (cloud only)"; done
exit "$missing"
