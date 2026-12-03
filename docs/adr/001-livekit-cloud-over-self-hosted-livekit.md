# 001 · livekit cloud over self hosted livekit

Accepted for the synthetic platform bootstrap.

**Context.** The pilot needs managed SIP media, dispatch, interruption handling and regional hosting with a small operating team.

**Decision.** Host the Python agent and rooms on LiveKit Cloud in us-east by default.

**Consequence.** Validate vendor scope and private network reachability. ECS task identity is unavailable to this runtime.
