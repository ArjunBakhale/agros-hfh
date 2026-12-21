# Architecture

Agros is an early, pre-EHR platform for proactive patient health management. The [operator-run synthetic check-in](PRODUCTION_CHECKIN.md) dials one consenting staff endpoint and dispatches the educator with the seeded patient fixture. The educator can record a signal and, on explicit acceptance, mark its education referral enrolled; this is an Agros record, not enrollment into an external program. There is no automated outreach, real patient onboarding, or hospital EHR integration.

```mermaid
flowchart LR
  Patient --> PSTN --> Twilio["Twilio · Elastic SIP Trunk"]
  Twilio <-->|SIP TLS and SRTP| SIP
  subgraph LK["LiveKit Cloud · media and agent trust boundary"]
    SIP --> Room --> Agent["Python agent"]
    Agent <--> Inference["LiveKit Inference"]
    Inference <--> STT["Deepgram STT"]
    Inference <--> TTS["Cartesia TTS"]
  end
  subgraph AWS["AWS · application trust boundary"]
    Agent <-->|signed TLS request| Bedrock
    Agent --> PL["PrivateLink endpoint service"] --> NLB["Internal TLS NLB"] --> API
    Browser --> Edge["Public HTTPS ALB / WAF"] --> Web["Next.js / Fargate"]
    Web --> NLB
    API --> DB["RDS PostgreSQL + event outbox"]
    DB <--> Worker["Fargate worker"]
    Worker <--> SQS["SQS + DLQ"]
    S3["Encrypted application S3 bucket · reserved"]
  end
```

Twilio supplies the number and carrier connection. LiveKit operates the SIP gateway, rooms, agent hosting, interruption handling and model routing. Only LiveKit credentials are needed for voice inference. The AWS plugin sends the current utterance to Bedrock for intent classification. The model cannot form a spoken answer or choose arbitrary HTTP URLs. The dialogue layer maps labels to bounded tools and controlled responses.

**Potential PHI path.** Caller audio and speech-derived content cross the carrier, LiveKit and inference-provider boundaries. Text crosses the AWS Bedrock boundary. The API receives controlled categories and opaque IDs. Even identifiers and call timestamps can become sensitive when linked to a person. No component in this release is approved for real patients.

**Request ownership.** Each environment has one fixture organization bound to the service credential. The API enforces ownership before writes and reads. Its Drizzle repository locks a call while finishing it. The completion event is the durable outbox. The worker publishes first and marks publication second, then locks the event while applying the consumer effect. Delivery can repeat safely. The public web container holds only the read credential. Browsers never receive a service token or access the internal API directly.

**Network.** Only the public web ALB receives public connections. PrivateLink terminates at a separate internal NLB. The NLB verifies network membership through the endpoint service and application authorization through the API. Balancers terminate client TLS and establish a second TLS connection to each registered target. ECS tasks generate an ephemeral certificate at startup. AWS target groups do not authenticate that certificate; ECS target registration and restricted security groups control which task can receive traffic. Database connections verify the RDS certificate. Database subnets have only the VPC route. Application tasks use NAT for AWS HTTPS APIs and image pulls. S3 is reserved for future approved application objects and has no runtime writer.

**Out of scope.** Real patient onboarding, production SSO, clinical advice, hospital messaging, recordings and transcript retention each require a separate design and approval.
