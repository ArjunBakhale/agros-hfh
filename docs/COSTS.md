# Pre-EHR development and testing costs

For a hosted synthetic test under the $30 planning limit, see the [single-host pilot profile](LOW_COST_PROFILE.md). It is separate from the staging and production designs below.

**Current project budget is $30 total per month.** Develop locally with synthetic data. `make dev` and `make smoke` use local containers and mocked voice providers, giving this path $0 in incremental AWS, LiveKit and Twilio charges. Keep hosted staging and its release workflow disabled under this budget.

## Monthly synthetic call test estimate

Assume six scheduled five-minute calls with consenting testers, three inbound and three outbound to ordinary contiguous-US local numbers. The agent, API and database run on the developer's computer while it is awake. The agent connects outbound to LiveKit Build and the API stays on loopback. Local tests with mocked voice providers cost $0 in vendor usage. [Local setup](LOCAL_DEVELOPMENT.md)

| Item | Monthly assumption | Estimated USD |
|---|---|---:|
| Twilio number | One US local number | $1.15 |
| Twilio calls | 15 inbound minutes × $0.0034 plus 15 outbound Zone 1 minutes × $0.0100 | $0.20 |
| LiveKit SIP | 30 minutes of the Build plan's 1,000 included third-party SIP minutes | $0 |
| Deepgram and Cartesia through LiveKit | 30 STT minutes × $0.0077 plus 18,000 TTS characters × $50 per million | $1.13 of the $2.50 included inference credit |
| Bedrock Nova Micro | 100,000 input and 10,000 output tokens on demand at the published example US rates | About half a cent |

**Expected provider usage bill is about $1.36 before taxes and fees** with the included LiveKit allowances available. Allow **$5/month** for this schedule. The owner's overall monthly ceiling is **$30**, and provider alerts do not enforce it across vendors. Check remaining credits, destination rates and any prepaid opening balance before buying a number. A required top-up can make the first cash payment higher than the usage estimate. If available credit runs out, pause testing. This estimate covers scheduled synthetic test calls and excludes patient traffic and 24/7 availability. [Twilio US rates](https://www.twilio.com/en-us/sip-trunking/pricing/us) · [LiveKit Build allowances and model rates](https://livekit.com/pricing.md) · [AWS Nova Micro token pricing](https://aws.amazon.com/blogs/machine-learning/cost-efficient-custom-text-to-sql-using-amazon-nova-micro-and-amazon-bedrock-on-demand-inference/)

## Future hosted staging

Staging provisions a single NAT gateway, small single-AZ RDS PostgreSQL instance and one task per running service. The NAT gateway, public IPv4, ALB, NLB, WAF, RDS, Fargate, PrivateLink, provisioned agent capacity and telephone number can generate charges even without a completed call. NAT in one AZ reduces fixed costs but adds a failure dependency and may incur inter-AZ traffic.

Call-driven costs include PSTN minutes, LiveKit media and hosting, STT, TTS, Bedrock input/output, and regional data transfer. Storage, backups, ECR images, state versions, KMS, Secrets Manager, SQS and CloudWatch usage also accumulate. Production defaults add redundant tasks, NAT per selected AZ, Multi-AZ database and longer backups. Confirm vendor plan eligibility and current rates before enabling a service.

Set AWS budgets, select vendor spending notifications and restrict Twilio destinations before any deployment. Stopping an agent or scaling ECS to zero does not remove database, load-balancer, NAT or telephone costs. Review deletion protection, backups and the separately retained Terraform state before any approved teardown.

## Staging decision

**Deferred full-stack estimate dated 2026-11-29, USD. This configuration exceeds the monthly budget.** LiveKit's billing dashboard showed the staging project on Build. Its CLI showed zero agents, links, SIP trunks and dispatch rules. Private Links are a Scale feature. AWS discovery succeeded in the existing management account. It found the required AZ, an active Nova Micro profile, no public hosted zones and no GitHub OIDC provider. The staging member account has yet to be selected. Twilio CLI is installed on the operator workstation, with no authenticated profile. Number ownership, destination-specific rates and tax remain unverified.

| Item | Quantity and pricing assumption | Idle month (730 hours) |
|---|---|---:|
| LiveKit | Reserve one full Scale billing period at $500 plus one $50 link. Bandwidth is $0.10/GB. Confirm the displayed charge, cancellation terms and effective dates before accepting the upgrade. [LiveKit pricing](https://livekit.com/pricing) | $550 |
| AWS networking | One NAT gateway at $0.045/hour, one ALB and one NLB at $0.0225/hour each, three assumed public IPv4 addresses at $0.005/hour. Actual IP count and capacity units vary. [VPC pricing](https://aws.amazon.com/vpc/pricing/) · [Load balancing](https://aws.amazon.com/elasticloadbalancing/pricing/) | $76.65 |
| AWS compute and DB | Three Linux x86 tasks at 0.25 vCPU and 0.5 GB each. One single-AZ PostgreSQL db.t4g.micro at $0.016/hour plus 20 GB gp3 at $0.115/GB-month. [Fargate](https://aws.amazon.com/fargate/pricing/) · [Regional RDS price list](https://pricing.us-east-1.amazonaws.com/offers/v1.0/aws/AmazonRDS/current/us-east-1/index.csv) | $41.01 |
| AWS security and DNS | One WAF ACL and one rule, one KMS key, six secrets including the managed DB credential, one public and one private DNS zone. Extra zones add cost. [WAF](https://aws.amazon.com/waf/pricing/) · [KMS](https://aws.amazon.com/kms/pricing/) · [Secrets Manager](https://aws.amazon.com/secrets-manager/pricing/) · [Route 53](https://aws.amazon.com/route53/pricing/) | $10.40 |
| Other AWS usage | Planning allowance for target capacity units, NAT processing and transfer, ECR, S3, SQS polling, backup storage, metrics, alarms and logs. Confirm actual usage after the first test. | $10–30 allowance |
| Twilio | One US local DID at $1.15/month. Local origination is $0.0034/min. US termination starts at $0.0011/min and varies by destination. Two five-minute tests imply a carrier usage floor of about $0.023 before rounding and fees. [Twilio US pricing](https://www.twilio.com/en-us/sip-trunking/pricing/us) | $1.15 |
| Domain | Manually register a standard, non-premium .com only after checking availability and the checkout total. AWS quotes $16 per year for registration and renewal. Reuse the registrar-created public zone when available. [Registrar price sheet](https://d32ze2gidvkk54.cloudfront.net/Amazon_Route_53_Domain_Registration_Pricing_20140731.pdf) | $16 annually |

**24-hour test window:** budget **$575–600 before tax** for a first billing period, including one full LiveKit plan/link charge, annual domain registration, monthly DID, one day of AWS uptime and two calls of up to five minutes each. This is a planning range, not a vendor commitment. Assume no subscription refund or service credits. Include STT, TTS, Bedrock streaming tokens, media/telephony and bandwidth in a $5 test-usage allowance. At Scale list rates ten STT minutes cost $0.065 and 2,000 TTS characters cost $0.075 before any included credits. Check Bedrock's US Geo tier and destination-specific carrier rate in the account before the test. [LiveKit inference](https://livekit.com/pricing.md) · [Bedrock pricing](https://aws.amazon.com/bedrock/pricing/)

**Idle 730-hour month:** about **$690–710 before tax**, plus the annual domain charge when due. This assumes low traffic, no reserved capacity, no premium support, and no extra observability subscriptions. The three public IPv4 addresses belong to the NAT and the two public ALB zones. The consumer endpoint is on LiveKit's side. Reconcile the actual invoice before a second billing period.

### Reconsidering hosted staging

A future hospital-funded rehearsal needs a separately approved budget, dedicated non-production account, domain, scoped access, verified provider terms and a teardown date. The owner handles purchases, billing and legal approvals. The current budget covers local development and bounded synthetic testing only.

### Completion and teardown evidence

Capture the rollout SHA, service revisions/digests, agent version and region, matched endpoint ID, healthy TLS probe, one opaque call ID per direction, one worker audit outcome per call, and vendor recording/retention settings. Monitor sanitized metrics, queue age and oldest unpublished completion. Verify rollback by restoring the previous task revisions and agent version when available; on first release suspend dispatch and traffic instead. Disable staging auto-deploy before teardown, drain jobs and SQS, review the destroy plan, preserve recoverable state and backups, and verify NAT gateways, IPs, both load balancers, ECS services and the private link have stopped incurring charges. Check LiveKit billing again after the downgrade and record remaining renewals.
