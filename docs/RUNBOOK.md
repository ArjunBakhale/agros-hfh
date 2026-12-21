# Operations

| Symptom | First check | Recovery |
|---|---|---|
| Web says unavailable | Internal API readiness, target health and read credential | Compare expected task revision and Secrets Manager version. Check private DNS and API TLS certificate. |
| Agent never greets | Named dispatch, agent region/project, private link status, API readiness | Match pending endpoint and AWS account. Verify the generated hostname, port 443, TLS server name and trusted certificate from the hosted agent. Local resolution of the link hostname is not a connectivity test. |
| Invalid or refused Bedrock classification | Active profile permissions, streaming entitlement, role assumption and model region | Inspect sanitized AWS error class in a synthetic isolated session. Revert to the last approved explicit model and ARN list. |
| Call remains open | Session shutdown callback or API availability at disconnect | Investigate the opaque call ID. Reissue the authenticated idempotent completion only when disconnection is independently confirmed. Abrupt host loss requires reconciliation. |
| Worker backlog | Queue age/depth, worker heartbeat, worker/database connectivity, DLQ alarm | Correct the cause and redrive only inspected synthetic events. Repeated valid event IDs apply one consumer effect. Never paste message bodies into tickets. |
| SIP failure or one-way audio | Trunk mapping, number allowlist, TLS/SRTP on both vendors, destination permissions | Test once from an authorized endpoint. Keep captures and recordings disabled. |
| Suspected sensitive data exposure | Stop test traffic and restrict access to the affected destination | Notify the hospital security owner using the incident channel. Preserve authorized evidence under incident policy. Never transfer content to GitHub. |

**Monitoring.** In CloudWatch use Agros/<environment> for ActiveCalls and CallCount (sampled by workers), CallDurationMs, API Latency (p50 and p95), setup outcomes at API registration, readiness failures and worker errors. Use Maximum for count gauges when multiple workers report. Inspect AWS/SQS queue depth, oldest message age and DLQ, ECS Container Insights and RDS metrics. Agent tool failures emit a fixed event in LiveKit runtime logs, independent of session recording. API registration counters cannot detect calls that fail at the carrier before dispatch. Use Twilio's aggregate SIP outcomes for that segment. Assign alarm subscriptions and a staffed responder before a patient rollout.

**Recovery drill.** Restore a backup to an isolated database, verify migrations, run the synthetic smoke and remove the drill environment under an approved change. Record restore time, retention, permissions and the responder in the private operations record. Live service verification must include a synthetic call in each direction and explicit vendor retention inspection.
