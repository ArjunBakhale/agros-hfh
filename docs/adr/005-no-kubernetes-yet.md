# 005 · no kubernetes yet

Accepted for the synthetic platform bootstrap.

**Context.** Three small application containers need private networking and rolling deployment.

**Decision.** Run the API, web and worker on ECS Fargate.

**Consequence.** Avoid cluster operations. Revisit orchestration only when a measurable requirement exceeds the platform.
