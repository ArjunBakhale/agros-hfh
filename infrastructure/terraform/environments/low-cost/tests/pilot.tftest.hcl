mock_provider "aws" {
  mock_data "aws_caller_identity" {
    override_during = plan
    defaults        = { arn = "arn:aws:sts::123456789012:assumed-role/agros-pilot-provisioner/test" }
  }
  mock_data "aws_ssm_parameter" {
    defaults = { value = "ami-0123456789abcdef0" }
  }
}

variables {
  account_id            = "123456789012"
  budget_email          = "operator@example.com"
  provisioner_role_name = "agros-pilot-provisioner"
}

run "guardrails_without_billable_host" {
  command = plan

  assert {
    condition     = length(aws_instance.host) == 0
    error_message = "The initial approval must not provision the host."
  }

  assert {
    condition     = aws_budgets_budget.pilot.limit_amount == "30" && aws_budgets_budget.pilot.time_unit == "MONTHLY" && length(aws_budgets_budget.pilot.notification) == 3
    error_message = "Expected a monthly $30 budget with three alerts."
  }

  assert {
    condition     = aws_budgets_budget_action.freeze.action_type == "APPLY_IAM_POLICY" && aws_budgets_budget_action.freeze.approval_model == "AUTOMATIC" && aws_budgets_budget_action.freeze.notification_type == "ACTUAL" && one(aws_budgets_budget_action.freeze.action_threshold).action_threshold_value == 30 && one(one(aws_budgets_budget_action.freeze.definition).iam_action_definition).roles == toset([var.provisioner_role_name])
    error_message = "The freeze must execute automatically at $30 actual and target only the dedicated provisioning role."
  }

  assert {
    condition     = jsondecode(aws_iam_policy.freeze.policy).Statement[0].Effect == "Deny" && !contains(jsondecode(aws_iam_policy.freeze.policy).Statement[0].NotAction, "ec2:RunInstances") && contains(jsondecode(aws_iam_policy.freeze.policy).Statement[0].NotAction, "ec2:StopInstances")
    error_message = "The deny policy must prevent new compute while preserving permission to stop existing compute."
  }

  assert {
    condition = alltrue([
      for action in ["budgets:ViewBudget", "budgets:DescribeBudgetAction", "budgets:ListTagsForResource", "ec2:Describe*", "ec2:TerminateInstances"] :
      contains(jsondecode(aws_iam_policy.freeze.policy).Statement[0].NotAction, action)
    ])
    error_message = "The freeze must leave the Budget refresh and EC2 termination permissions needed for host-only teardown."
  }
}

run "single_egress_only_host" {
  command = plan

  variables {
    enable_host       = true
    bedrock_resources = ["arn:aws:bedrock:us-east-1::foundation-model/amazon.nova-micro-v1:0"]
  }

  assert {
    condition     = length(aws_instance.host) == 1 && aws_instance.host[0].instance_type == "t3.small" && length(aws_security_group.host.ingress) == 0 && !aws_subnet.host.map_public_ip_on_launch
    error_message = "Expected one egress-only host and no automatic public IP at the subnet level."
  }

  assert {
    condition     = anytrue([for rule in aws_vpc_security_group_egress_rule.host : rule.ip_protocol == "tcp" && rule.from_port == 80 && rule.to_port == 80])
    error_message = "Fresh host builds need TCP/80 egress for the Node base image's Debian apt mirrors."
  }

  assert {
    condition     = one(aws_instance.host[0].metadata_options).http_tokens == "required" && one(aws_instance.host[0].root_block_device).encrypted && one(aws_instance.host[0].credit_specification).cpu_credits == "standard"
    error_message = "Expected IMDSv2, encrypted storage and no paid CPU credit bursts."
  }

  assert {
    condition     = aws_sqs_queue.calls.sqs_managed_sse_enabled && aws_sqs_queue.dlq.sqs_managed_sse_enabled
    error_message = "The queue and DLQ must both encrypt messages at rest."
  }
}

run "reject_launch_outside_budget_role" {
  command = plan

  variables {
    enable_host       = true
    bedrock_resources = ["arn:aws:bedrock:us-east-1::foundation-model/amazon.nova-micro-v1:0"]
  }

  override_data {
    target          = data.aws_caller_identity.provisioner[0]
    override_during = plan
    values          = { arn = "arn:aws:sts::123456789012:assumed-role/admin/test" }
  }

  expect_failures = [aws_instance.host[0]]
}
