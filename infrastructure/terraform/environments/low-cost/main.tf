terraform {
  required_version = ">= 1.10, < 2.0"
  required_providers {
    aws = { source = "hashicorp/aws", version = "~> 6.0" }
  }
  backend "local" {}
}

variable "account_id" {
  description = "Dedicated synthetic pilot AWS account; never the staging or production account."
  type        = string
  validation {
    condition     = can(regex("^[0-9]{12}$", var.account_id))
    error_message = "Use the 12-digit pilot account ID."
  }
}

variable "budget_email" {
  description = "Monitored notification recipient."
  type        = string
}

variable "provisioner_role_name" {
  description = "Existing, pathless, dedicated IAM role for all billable pilot provisioning."
  type        = string
  validation {
    condition     = can(regex("^[A-Za-z0-9+=,.@_-]{1,64}$", var.provisioner_role_name))
    error_message = "Provide an IAM role name without a path."
  }
}

variable "az" {
  type    = string
  default = "us-east-1a"
}

variable "enable_host" {
  description = "Launch the billable pilot host only after the budget/action and test window are approved."
  type        = bool
  default     = false
}

variable "bedrock_resources" {
  description = "Exact approved inference-profile ARN and destination model ARNs."
  type        = set(string)
  default     = []
  validation {
    condition     = alltrue([for arn in var.bedrock_resources : startswith(arn, "arn:aws:bedrock:") && !strcontains(arn, "*") && !strcontains(arn, "?")])
    error_message = "Use exact Bedrock ARNs without wildcards."
  }
}

provider "aws" {
  region              = "us-east-1"
  allowed_account_ids = [var.account_id]
  default_tags {
    tags = { Project = "agros-low-cost", Data = "synthetic-only" }
  }
}

locals {
  name            = "agros-low-cost"
  provisioner_arn = "arn:aws:iam::${var.account_id}:role/${var.provisioner_role_name}"
}

resource "aws_vpc" "pilot" {
  cidr_block           = "10.51.0.0/24"
  enable_dns_support   = true
  enable_dns_hostnames = true
}

resource "aws_subnet" "host" {
  vpc_id                  = aws_vpc.pilot.id
  cidr_block              = aws_vpc.pilot.cidr_block
  availability_zone       = var.az
  map_public_ip_on_launch = false
}

resource "aws_internet_gateway" "pilot" { vpc_id = aws_vpc.pilot.id }

resource "aws_route_table" "host" {
  vpc_id = aws_vpc.pilot.id
  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.pilot.id
  }
}

resource "aws_route_table_association" "host" {
  subnet_id      = aws_subnet.host.id
  route_table_id = aws_route_table.host.id
}

resource "aws_security_group" "host" {
  name    = local.name
  vpc_id  = aws_vpc.pilot.id
  ingress = []
}

resource "aws_vpc_security_group_egress_rule" "host" {
  for_each          = { apt_http = ["tcp", 80, 80], https = ["tcp", 443, 443], rtc_tcp = ["tcp", 7881, 7881], turn = ["udp", 3478, 3478], rtc_udp = ["udp", 50000, 60000] }
  security_group_id = aws_security_group.host.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = each.value[0]
  from_port         = each.value[1]
  to_port           = each.value[2]
}

resource "aws_sqs_queue" "dlq" {
  name                      = "${local.name}-dlq"
  sqs_managed_sse_enabled   = true
  message_retention_seconds = 86400
}

resource "aws_sqs_queue" "calls" {
  name                    = "${local.name}-calls"
  sqs_managed_sse_enabled = true
  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.dlq.arn
    maxReceiveCount     = 5
  })
}

resource "aws_iam_role" "host" {
  name = "${local.name}-host"
  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Principal = { Service = "ec2.amazonaws.com" }, Action = "sts:AssumeRole" }]
  })
}

resource "aws_iam_role_policy_attachment" "ssm" {
  role       = aws_iam_role.host.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_role_policy" "host" {
  name = local.name
  role = aws_iam_role.host.name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = concat(
      [{ Effect = "Allow", Action = ["sqs:SendMessage", "sqs:ReceiveMessage", "sqs:DeleteMessage"], Resource = aws_sqs_queue.calls.arn }],
      length(var.bedrock_resources) == 0 ? [] : [{ Effect = "Allow", Action = ["bedrock:InvokeModelWithResponseStream"], Resource = var.bedrock_resources }]
    )
  })
}

resource "aws_iam_instance_profile" "host" {
  name = local.name
  role = aws_iam_role.host.name
}

data "aws_ssm_parameter" "ami" {
  count = var.enable_host ? 1 : 0
  name  = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

data "aws_caller_identity" "provisioner" {
  count = var.enable_host ? 1 : 0
}

resource "aws_instance" "host" {
  count                       = var.enable_host ? 1 : 0
  ami                         = nonsensitive(data.aws_ssm_parameter.ami[0].value)
  instance_type               = "t3.small"
  subnet_id                   = aws_subnet.host.id
  associate_public_ip_address = true
  vpc_security_group_ids      = [aws_security_group.host.id]
  iam_instance_profile        = aws_iam_instance_profile.host.name
  monitoring                  = false

  credit_specification { cpu_credits = "standard" }

  metadata_options {
    http_tokens                 = "required"
    http_put_response_hop_limit = 2
  }

  root_block_device {
    encrypted             = true
    volume_type           = "gp3"
    volume_size           = 24
    delete_on_termination = true
  }

  lifecycle {
    ignore_changes = [ami]

    precondition {
      condition     = startswith(data.aws_caller_identity.provisioner[0].arn, "arn:aws:sts::${var.account_id}:assumed-role/${var.provisioner_role_name}/")
      error_message = "Assume the dedicated budget-scoped provisioner role before launching the host."
    }
    precondition {
      condition     = length(var.bedrock_resources) > 0
      error_message = "Select approved Bedrock inference resources before launching the host."
    }
  }

  depends_on = [aws_budgets_budget_action.freeze, aws_route_table_association.host, aws_iam_role_policy_attachment.ssm, aws_iam_role_policy.host]
}

output "instance_id" { value = try(aws_instance.host[0].id, null) }
output "queue_url" { value = aws_sqs_queue.calls.url }
