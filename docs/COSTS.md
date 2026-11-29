# Pilot costs

Staging provisions a single NAT gateway, small single-AZ RDS PostgreSQL instance and one task per running service. The NAT gateway, public IPv4, ALB, NLB, WAF, RDS, Fargate, PrivateLink, provisioned agent capacity and telephone number can generate charges even without a completed call. NAT in one AZ reduces fixed costs but adds a failure dependency and may incur inter-AZ traffic.

Call-driven costs include PSTN minutes, LiveKit media and hosting, STT, TTS, Bedrock input/output, and regional data transfer. Storage, backups, ECR images, state versions, KMS, Secrets Manager, SQS and CloudWatch usage also accumulate. Production defaults add redundant tasks, NAT per selected AZ, Multi-AZ database and longer backups. Confirm vendor plan eligibility and current rates before enabling a service.

Set AWS budgets, select vendor spending notifications and restrict Twilio destinations before any deployment. Stopping an agent or scaling ECS to zero does not remove database, load-balancer, NAT or telephone costs. Review deletion protection, backups and the separately retained Terraform state before any approved teardown.
