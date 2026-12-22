resource "aws_budgets_budget" "pilot" {
  name         = local.name
  budget_type  = "COST"
  limit_amount = "30"
  limit_unit   = "USD"
  time_unit    = "MONTHLY"

  cost_types {
    include_credit = false
    include_refund = false
  }

  dynamic "notification" {
    for_each = { early = [50, "ACTUAL"], forecast = [80, "FORECASTED"], limit = [100, "ACTUAL"] }
    content {
      comparison_operator        = "GREATER_THAN"
      threshold                  = notification.value[0]
      threshold_type             = "PERCENTAGE"
      notification_type          = notification.value[1]
      subscriber_email_addresses = [var.budget_email]
    }
  }
}

resource "aws_iam_policy" "freeze" {
  name = "${local.name}-budget-freeze"
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Deny"
        NotAction = [
          "sts:GetCallerIdentity", "tag:GetResources",
          "budgets:ViewBudget", "budgets:DescribeBudgetAction", "budgets:ListTagsForResource",
          "ec2:Describe*", "ec2:StopInstances", "ec2:TerminateInstances", "ec2:Delete*",
          "ec2:DisassociateRouteTable", "ec2:DetachInternetGateway",
          "sqs:GetQueue*", "sqs:ListQueueTags", "sqs:DeleteQueue",
          "iam:Get*", "iam:List*", "iam:Delete*", "iam:RemoveRoleFromInstanceProfile", "iam:DetachRolePolicy",
          "ssm:GetParameter"
        ]
        Resource = "*"
      },
      {
        Effect   = "Deny"
        Action   = ["iam:DetachRolePolicy", "iam:DeleteRole"]
        Resource = local.provisioner_arn
      }
    ]
  })
}

resource "aws_iam_role" "budget" {
  name = "${local.name}-budget"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow", Principal = { Service = "budgets.amazonaws.com" }, Action = "sts:AssumeRole"
      Condition = { StringEquals = { "aws:SourceAccount" = var.account_id } }
    }]
  })
}

resource "aws_iam_role_policy" "budget" {
  name = local.name
  role = aws_iam_role.budget.name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect    = "Allow"
        Action    = ["iam:AttachRolePolicy", "iam:DetachRolePolicy"]
        Resource  = local.provisioner_arn
        Condition = { ArnEquals = { "iam:PolicyARN" = aws_iam_policy.freeze.arn } }
      },
      {
        Effect   = "Allow"
        Action   = ["iam:GetRole", "iam:ListAttachedRolePolicies"]
        Resource = local.provisioner_arn
      }
    ]
  })
}

resource "aws_budgets_budget_action" "freeze" {
  budget_name        = aws_budgets_budget.pilot.name
  action_type        = "APPLY_IAM_POLICY"
  approval_model     = "AUTOMATIC"
  notification_type  = "ACTUAL"
  execution_role_arn = aws_iam_role.budget.arn

  action_threshold {
    action_threshold_type  = "ABSOLUTE_VALUE"
    action_threshold_value = 30
  }

  definition {
    iam_action_definition {
      policy_arn = aws_iam_policy.freeze.arn
      roles      = [var.provisioner_role_name]
    }
  }

  subscriber {
    address           = var.budget_email
    subscription_type = "EMAIL"
  }

  depends_on = [aws_iam_role_policy.budget]
}
