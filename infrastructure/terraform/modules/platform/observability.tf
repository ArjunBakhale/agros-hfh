locals {
  filters = {
    Latency             = { service = "api", pattern = "{ $.event = \"http.request\" }", value = "$.duration_ms" }
    ApiFailure          = { service = "api", pattern = "{ $.event = \"api.failure\" }", value = "1" }
    DatabaseUnavailable = { service = "api", pattern = "{ $.status = 503 }", value = "1" }
    WorkerFailure       = { service = "worker", pattern = "{ $.level = 50 }", value = "1" }
    SetupSucceeded      = { service = "api", pattern = "{ ($.route = \"/v1/calls/:callId\") && ($.method = \"PUT\") && ($.status = 200) }", value = "1" }
    SetupFailed         = { service = "api", pattern = "{ ($.route = \"/v1/calls/:callId\") && ($.method = \"PUT\") && ($.status >= 400) }", value = "1" }
    CallDurationMs      = { service = "api", pattern = "{ $.event = \"call.completed\" }", value = "$.duration_ms" }
  }
}
resource "aws_cloudwatch_log_metric_filter" "app" {
  for_each       = local.filters
  name           = each.key
  log_group_name = aws_cloudwatch_log_group.app[each.value.service].name
  pattern        = each.value.pattern
  metric_transformation {
    name      = each.key
    namespace = "Agros/${var.environment}"
    value     = each.value.value
  }
}
resource "aws_cloudwatch_metric_alarm" "dlq" {
  alarm_name          = "${local.name}-dead-letter"
  namespace           = "AWS/SQS"
  metric_name         = "ApproximateNumberOfMessagesVisible"
  dimensions          = { QueueName = aws_sqs_queue.dlq.name }
  statistic           = "Maximum"
  period              = 60
  evaluation_periods  = 1
  threshold           = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  treat_missing_data  = "notBreaching"
}
resource "aws_cloudwatch_metric_alarm" "failures" {
  for_each            = toset(["ApiFailure", "WorkerFailure"])
  alarm_name          = "${local.name}-${each.key}"
  namespace           = "Agros/${var.environment}"
  metric_name         = each.key
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  threshold           = 3
  comparison_operator = "GreaterThanOrEqualToThreshold"
  treat_missing_data  = "notBreaching"
}
output "migration_network" { value = jsonencode({ awsvpcConfiguration = { subnets = values(aws_subnet.app)[*].id, securityGroups = [aws_security_group.sg["migration"].id], assignPublicIp = "DISABLED" } }) }
