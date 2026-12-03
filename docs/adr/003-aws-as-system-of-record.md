# 003 · aws as system of record

Accepted for the synthetic platform bootstrap.

**Context.** Hospital workflows need an auditable organization-scoped application store and retryable side effects.

**Decision.** Use RDS PostgreSQL, an outbox, SQS and Fargate in AWS.

**Consequence.** The API owns writes. LiveKit rooms carry transient session state. Schema migration and recovery are AWS operational responsibilities.
