# Local development

Use Node 24, pnpm 9.15.4, Python 3.12 through uv, Make, Docker with Compose v2, and a running Docker engine. On macOS install Docker Desktop, then run `open -a Docker`. Install uv with `brew install uv` and pnpm with `npm install -g pnpm@9.15.4`. CI uses Terraform 1.13.5. The cloud CLIs are optional on a developer laptop.

From the repository root run `make install doctor dev`. Install generates a private, ignored .env with random local credentials and syncs both lockfiles. Compose binds PostgreSQL, API and web to loopback on 55432, 8080 and 3000. ElasticMQ stays inside the Compose network. The migration job applies SQL and seeds a fixture before API and worker startup.

```sh
curl --fail http://localhost:8080/health/live
curl --fail http://localhost:8080/health/ready
make lint test smoke build
make terraform-validate
docker compose ps
docker compose stop
```

Node integration tests create and remove a separate local test database. Agent tests use controlled intents and a real LiveKit session with mocked providers. Smoke calls the real local API and checks the web detail page. No test dials a number. Use `docker compose logs --tail=30 worker` to diagnose a local backlog. Keep only synthetic inputs in this environment.

To intentionally test paid speech inference from the console, use a dedicated synthetic LiveKit project, configure its credentials privately, start the local API, export its token and URL, and select an authorized Bedrock model and AWS profile. From services/agent run `uv run python agent.py console`. The current agent uses controlled replies in these synthetic sessions. Stop the process to end the test. Never place project secrets in shell history or commit a generated environment file.

Add a schema change in packages/database/src/schema.ts, then run `pnpm --filter @agros/database exec drizzle-kit generate --name <description>`. Review SQL and snapshot together. Run `make test` against an empty database and exercise upgrades on a disposable copy. Use compatible additive changes before deploying new readers or writers.
