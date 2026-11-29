data "aws_caller_identity" "current" {}
locals {
  apps  = toset(["api", "web", "worker"])
  tasks = setunion(local.apps, toset(["migration"]))
  secret_map = {
    api       = { DATABASE_URL = "api-db", API_SERVICE_TOKEN = "api-token", WEB_READ_TOKEN = "web-token" }
    web       = { WEB_READ_TOKEN = "web-token" }
    worker    = { DATABASE_URL = "worker-db" }
    migration = { DATABASE_URL = "migration-db" }
  }
  env_map = {
    api       = { ORGANIZATION_ID = "00000000-0000-4000-8000-000000000001" }
    web       = { API_INTERNAL_BASE_URL = "https://${var.api_domain}" }
    worker    = { QUEUE_URL = aws_sqs_queue.calls.url }
    migration = {}
  }
  ports = { api = 8080, web = 3000, worker = 0, migration = 0 }
  health = {
    api    = "NODE_EXTRA_CA_CERTS=/tmp/agros-task-tls/cert.pem node -e \"fetch('https://127.0.0.1:8080/health/live').then(r=>process.exit(r.ok?0:1)).catch(()=>process.exit(1))\""
    web    = "NODE_EXTRA_CA_CERTS=/tmp/agros-task-tls/cert.pem node -e \"fetch('https://127.0.0.1:3000').then(r=>process.exit(r.ok?0:1)).catch(()=>process.exit(1))\""
    worker = "node -e \"process.exit(Date.now()-Number(require('fs').readFileSync('/tmp/worker-heartbeat'))<90000?0:1)\""
  }
  assume_task = jsonencode({ Version = "2012-10-17", Statement = [{ Effect = "Allow", Principal = { Service = "ecs-tasks.amazonaws.com" }, Action = "sts:AssumeRole" }] })
}
resource "aws_ecr_repository" "app" {
  for_each             = local.apps
  name                 = "${local.name}/${each.key}"
  image_tag_mutability = "IMMUTABLE"
  image_scanning_configuration { scan_on_push = true }
}
resource "aws_ecs_cluster" "main" {
  name = local.name
  setting {
    name  = "containerInsights"
    value = "enabled"
  }
}
resource "aws_cloudwatch_log_group" "app" {
  for_each          = local.tasks
  name              = "/ecs/${local.name}/${each.key}"
  retention_in_days = var.environment == "production" ? 90 : 14
}
resource "aws_iam_role" "execution" {
  for_each           = local.tasks
  name               = "${local.name}-exec-${each.key}"
  assume_role_policy = local.assume_task
}
resource "aws_iam_role_policy" "execution" {
  for_each = local.tasks
  role     = aws_iam_role.execution[each.key].id
  policy = jsonencode({ Version = "2012-10-17", Statement = [
    { Effect = "Allow", Action = ["ecr:GetAuthorizationToken"], Resource = "*" },
    { Effect = "Allow", Action = ["ecr:GetDownloadUrlForLayer", "ecr:BatchGetImage", "ecr:BatchCheckLayerAvailability"], Resource = aws_ecr_repository.app[each.key == "migration" ? "api" : each.key].arn },
    { Effect = "Allow", Action = ["logs:CreateLogStream", "logs:PutLogEvents"], Resource = "${aws_cloudwatch_log_group.app[each.key].arn}:*" },
    { Effect = "Allow", Action = ["secretsmanager:GetSecretValue"], Resource = [for secret in values(local.secret_map[each.key]) : aws_secretsmanager_secret.app[secret].arn] },
    { Effect = "Allow", Action = ["kms:Decrypt"], Resource = aws_kms_key.data.arn, Condition = { StringEquals = { "kms:ViaService" = "secretsmanager.${var.region}.amazonaws.com" } } }
  ] })
}
resource "aws_iam_role" "task" {
  for_each           = local.tasks
  name               = "${local.name}-task-${each.key}"
  assume_role_policy = local.assume_task
}
resource "aws_iam_role_policy" "queue" {
  role = aws_iam_role.task["worker"].id
  policy = jsonencode({ Version = "2012-10-17", Statement = [
    { Effect = "Allow", Action = ["sqs:SendMessage", "sqs:ReceiveMessage", "sqs:DeleteMessage"], Resource = aws_sqs_queue.calls.arn },
    { Effect = "Allow", Action = ["kms:GenerateDataKey", "kms:Decrypt"], Resource = aws_kms_key.data.arn, Condition = { StringEquals = { "kms:ViaService" = "sqs.${var.region}.amazonaws.com" } } }
  ] })
}
resource "aws_ecs_task_definition" "app" {
  for_each                 = var.services_enabled ? local.tasks : toset([])
  family                   = "${local.name}-${each.key}"
  network_mode             = "awsvpc"
  requires_compatibilities = ["FARGATE"]
  cpu                      = "256"
  memory                   = "512"
  execution_role_arn       = aws_iam_role.execution[each.key].arn
  task_role_arn            = aws_iam_role.task[each.key].arn
  container_definitions = jsonencode([merge({
    name             = each.key, essential = true, user = "1000",
    image            = "${aws_ecr_repository.app[each.key == "migration" ? "api" : each.key].repository_url}@${var.image_digests[each.key == "migration" ? "api" : each.key]}",
    environment      = [for k, v in merge({ ENVIRONMENT = var.environment, AWS_REGION = var.region }, local.env_map[each.key]) : { name = k, value = v }],
    secrets          = [for k, v in local.secret_map[each.key] : { name = k, valueFrom = aws_secretsmanager_secret.app[v].arn }],
    logConfiguration = { logDriver = "awslogs", options = { "awslogs-group" = aws_cloudwatch_log_group.app[each.key].name, "awslogs-region" = var.region, "awslogs-stream-prefix" = "task" } }
    }, each.key == "web" ? { command = ["node", "apps/web/start.mjs"] } : {}, each.key == "migration" ? { command = ["sh", "-ec", "pnpm exec tsx packages/database/src/migrate.ts && pnpm exec tsx packages/database/src/grants.ts && pnpm exec tsx packages/database/src/seed.ts"] } : {},
    each.key != "migration" ? { healthCheck = { command = ["CMD-SHELL", lookup(local.health, each.key, "exit 1")], interval = 30, timeout = 5, retries = 3, startPeriod = 60 } } : {},
  local.ports[each.key] > 0 ? { portMappings = [{ containerPort = local.ports[each.key], protocol = "tcp" }] } : {})])
}
resource "aws_ecs_service" "app" {
  for_each        = var.services_enabled ? local.apps : toset([])
  name            = each.key
  cluster         = aws_ecs_cluster.main.id
  task_definition = aws_ecs_task_definition.app[each.key].arn
  desired_count   = 0
  launch_type     = "FARGATE"
  deployment_circuit_breaker {
    enable   = true
    rollback = true
  }
  network_configuration {
    subnets          = values(aws_subnet.app)[*].id
    security_groups  = [aws_security_group.sg[each.key].id]
    assign_public_ip = false
  }
  dynamic "load_balancer" {
    for_each = each.key == "worker" ? [] : [each.key]
    content {
      target_group_arn = each.key == "api" ? aws_lb_target_group.api.arn : aws_lb_target_group.web.arn
      container_name   = each.key
      container_port   = local.ports[each.key]
    }
  }
  depends_on = [aws_lb_listener.web, aws_lb_listener.api]
  lifecycle { ignore_changes = [task_definition, desired_count] }
}
