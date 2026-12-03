resource "aws_iam_role" "deploy" {
  name               = "${local.name}-deploy"
  assume_role_policy = jsonencode({ Version = "2012-10-17", Statement = [{ Effect = "Allow", Principal = { Federated = var.github_oidc_arn }, Action = "sts:AssumeRoleWithWebIdentity", Condition = { StringEquals = { "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com", "token.actions.githubusercontent.com:sub" = "repo:${var.github_repo}:environment:${var.environment}" } } }] })
}
output "deployment_role" { value = aws_iam_role.deploy.arn }
resource "aws_iam_role_policy" "deploy" {
  role = aws_iam_role.deploy.id
  policy = jsonencode({ Version = "2012-10-17", Statement = [
    { Effect = "Allow", Action = ["ecr:GetAuthorizationToken", "ecs:RegisterTaskDefinition", "ecs:DescribeTaskDefinition"], Resource = "*" },
    { Effect = "Allow", Action = ["ecr:BatchGetImage", "ecr:DescribeImages", "ecr:BatchCheckLayerAvailability", "ecr:InitiateLayerUpload", "ecr:UploadLayerPart", "ecr:CompleteLayerUpload", "ecr:PutImage", "ecr:GetDownloadUrlForLayer"], Resource = values(aws_ecr_repository.app)[*].arn },
    { Effect = "Allow", Action = ["ecs:UpdateService", "ecs:DescribeServices"], Resource = [for name in local.apps : "arn:aws:ecs:${var.region}:${data.aws_caller_identity.current.account_id}:service/${local.name}/${name}"] },
    { Effect = "Allow", Action = ["ecs:RunTask"], Resource = "arn:aws:ecs:${var.region}:${data.aws_caller_identity.current.account_id}:task-definition/${local.name}-migration:*", Condition = { ArnEquals = { "ecs:cluster" = aws_ecs_cluster.main.arn } } },
    { Effect = "Allow", Action = ["ecs:DescribeTasks"], Resource = "arn:aws:ecs:${var.region}:${data.aws_caller_identity.current.account_id}:task/${local.name}/*" },
    { Effect = "Allow", Action = ["iam:PassRole"], Resource = concat(values(aws_iam_role.execution)[*].arn, values(aws_iam_role.task)[*].arn), Condition = { StringEquals = { "iam:PassedToService" = "ecs-tasks.amazonaws.com" } } }
  ] })
}
resource "aws_iam_user" "agent" { name = "${local.name}-agent-bootstrap" }
resource "aws_iam_role" "agent" {
  name               = "${local.name}-bedrock"
  assume_role_policy = jsonencode({ Version = "2012-10-17", Statement = [{ Effect = "Allow", Principal = { AWS = aws_iam_user.agent.arn }, Action = "sts:AssumeRole" }] })
}
resource "aws_iam_user_policy" "agent" {
  user   = aws_iam_user.agent.name
  policy = jsonencode({ Version = "2012-10-17", Statement = [{ Effect = "Allow", Action = "sts:AssumeRole", Resource = aws_iam_role.agent.arn }] })
}
resource "aws_iam_role_policy" "bedrock" {
  count  = length(var.bedrock_resources) > 0 ? 1 : 0
  role   = aws_iam_role.agent.id
  policy = jsonencode({ Version = "2012-10-17", Statement = [{ Effect = "Allow", Action = ["bedrock:InvokeModelWithResponseStream"], Resource = var.bedrock_resources }] })
  lifecycle {
    precondition {
      condition     = alltrue([for arn in var.bedrock_resources : startswith(arn, "arn:aws:bedrock:") && !strcontains(arn, "*")])
      error_message = "Supply exact approved Bedrock resource ARNs."
    }
  }
}
