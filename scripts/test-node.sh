#!/usr/bin/env bash
set -euo pipefail
# A separate ephemeral database prevents an active development worker from racing retry tests.
db="agros_test_$(date +%s)_$$"
docker compose exec -T db createdb -U agros "$db"
trap 'docker compose exec -T db dropdb -U agros "$db"' EXIT
set -a
source .env
set +a
export ENVIRONMENT=test DATABASE_URL="${DATABASE_URL%/*}/$db"
pnpm exec tsx packages/database/src/migrate.ts
pnpm exec tsx packages/database/src/seed.ts
pnpm test
