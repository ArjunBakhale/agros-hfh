# Devin engineering handoff

## Before starting any task

1. Read ARCHITECTURE.md.
2. Read SECURITY.md.
3. Determine whether the change affects PHI flow.
4. Do not introduce a new third-party provider without explicit human approval.
5. Do not enable audio/transcript retention without explicit human approval.
6. Run the full relevant test suite.
7. Update an ADR if the architectural boundary changes.

## System map

Agros is an early version of the proactive patient health platform, before hospital EHR integration. The voice agent is intended to check in with patients proactively and connect them to education programs when signals indicate a need. The current synthetic-only workflow supports non-clinical education, recording interest and requesting human follow-up; it does not automate outreach or enrollment.

The Next.js server in apps/web reads synthetic calls. services/api owns internal HTTP authorization, validation and transactions. services/worker publishes and consumes call completion. services/agent runs on LiveKit Cloud. All patient-facing speech comes from controlled application content. The classifier instructions live in services/agent/prompts. AWS is the system of record. Twilio owns carrier routing.

packages/contracts contains Zod request and queue contracts, packages/database holds typed tables and SQL migrations, packages/config validates service environments and packages/logging owns permitted metadata. infrastructure/terraform separates account bootstrap from the shared platform and its two environment roots. scripts/bootstrap contains identity diagnostics and first-time setup. GitHub workflows verify the checkout and release environment-scoped artifacts.

## Working changes

- Start with `make install doctor dev`. Run `make lint test smoke build terraform-validate`. The smoke test uses local HTTP and no paid models. See [local development](LOCAL_DEVELOPMENT.md).
- **New endpoint:** define a strict request contract, select a read/write credential, enforce organization ownership in the repository, use stable error codes and test malformed, unauthorized and cross-organization requests. Never return an upstream exception or log request content.
- **New tool:** first define the approved data and spoken response. Add the internal endpoint and Python client method. Map a bounded classifier label in dialogue.py, update the prompt, and test both persistence success and failure. The agent must never invent a successful handoff.
- **New event:** version the message in contracts, append it in the domain transaction, publish through the outbox and deduplicate the consumer effect inside its transaction. Test duplicate receipt and failure before acknowledgment.
- **Schema changes:** generate and review the Drizzle migration, including upgrades and database-role grants. The one-off ECS migration task runs before rolling updates. Keep the previous app release compatible with the new schema until rollout succeeds.
- **Release:** follow [cloud setup](CLOUD_SETUP.md) for a new environment and [deployment](DEPLOYMENT.md) for an existing one. Staging is opt-in after tests on main. Production needs a manual protected Environment approval and a verified main commit.
- **Invariants:** never weaken organization scoping, expose the internal API/RDS, add direct STT/TTS credentials, put caller text in logs or queue messages, or turn a synthetic follow-up into a clinical workflow without review. Review [security](SECURITY.md) before altering any provider, persistence or telemetry path.

**First hosted rehearsal.** Follow the [combined staging decision](COSTS.md#staging-decision) and [cloud setup](CLOUD_SETUP.md) from account discovery through teardown. An agent registered as `agros-bootstrap` deliberately declines every job. Set `AGENT_MODE=active` only after the matched private link is healthy and the runtime secrets are ready. Before creating any telephony resources, use the preview commands in [telephony setup](../scripts/bootstrap/twilio-livekit.md) to detect drift.
