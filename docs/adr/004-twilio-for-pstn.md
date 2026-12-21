# 004 · twilio for pstn

Accepted for the early pre-EHR platform.

**Context.** The platform requires inbound and outbound carrier connectivity. Outbound calls support the intended proactive check-in workflow.

**Decision.** Use Twilio numbers and secured Elastic SIP Trunking to LiveKit.

**Consequence.** Operators manage telephone numbers, trusted source ranges, test-call approvals and SIP credential rotation.
