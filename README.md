# Agros healthcare voice pilot

A synthetic caller can ask about a sample education program, record interest, or request human follow-up. The API stores the outcome in PostgreSQL and a worker processes call completion. The local demo requires no cloud accounts.

```sh
make doctor
make install
make dev
make test
make smoke
```

Open [local status](http://localhost:3000) and [synthetic calls](http://localhost:3000/calls). The smoke test drives the same Python HTTP tool client used by a deployed agent. **Use synthetic data only.** Follow-up requests are database records. There is no staffed hospital work queue in this release.

| Start here | Purpose |
|---|---|
| [Local development](docs/LOCAL_DEVELOPMENT.md) | Install, run, test and troubleshoot |
| [Architecture](docs/ARCHITECTURE.md) and [security](docs/SECURITY.md) | Trust boundaries, data flows and PHI gates |
| [Cloud setup](docs/CLOUD_SETUP.md) | From empty accounts to staging |
| [Deployment](docs/DEPLOYMENT.md), [runbook](docs/RUNBOOK.md), [costs](docs/COSTS.md) | Operate a release |
| [Devin handoff](docs/DEVIN_HANDOFF.md) and [decisions](docs/adr) | Extend the platform safely |

For the first hosted trial, see the [combined staging budget and approval package](docs/COSTS.md#staging-decision) and [provider setup sequence](docs/CLOUD_SETUP.md). `make staging-preflight` checks the selected accounts and inventories resources without provisioning them.
