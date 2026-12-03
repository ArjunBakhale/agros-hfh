resource "aws_acm_certificate" "tls" {
  domain_name               = var.web_domain
  subject_alternative_names = [var.api_domain]
  validation_method         = "DNS"
  lifecycle { create_before_destroy = true }
}
locals { validation_records = { for item in aws_acm_certificate.tls.domain_validation_options : item.domain_name => item } }
resource "aws_route53_record" "validation" {
  for_each = toset([var.web_domain, var.api_domain])
  zone_id  = var.zone_id
  name     = local.validation_records[each.key].resource_record_name
  type     = local.validation_records[each.key].resource_record_type
  records  = [local.validation_records[each.key].resource_record_value]
  ttl      = 60
}
resource "aws_acm_certificate_validation" "tls" {
  certificate_arn         = aws_acm_certificate.tls.arn
  validation_record_fqdns = values(aws_route53_record.validation)[*].fqdn
}
resource "aws_lb" "web" {
  name               = "${local.name}-web"
  internal           = false
  load_balancer_type = "application"
  subnets            = values(aws_subnet.public)[*].id
  security_groups    = [aws_security_group.sg["alb"].id]

}
resource "aws_lb_target_group" "web" {
  name        = "${local.name}-web"
  vpc_id      = aws_vpc.main.id
  target_type = "ip"
  port        = 3000
  protocol    = "HTTPS"
  health_check {
    protocol = "HTTPS"
    path     = "/"
  }
}
resource "aws_lb_listener" "web" {
  load_balancer_arn = aws_lb.web.arn
  port              = 443
  protocol          = "HTTPS"
  ssl_policy        = "ELBSecurityPolicy-TLS13-1-2-2021-06"
  certificate_arn   = aws_acm_certificate_validation.tls.certificate_arn
  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.web.arn
  }
}
resource "aws_lb" "api" {
  name                                                         = "${local.name}-api"
  internal                                                     = true
  load_balancer_type                                           = "network"
  subnets                                                      = values(aws_subnet.app)[*].id
  security_groups                                              = [aws_security_group.sg["nlb"].id]
  enable_cross_zone_load_balancing                             = true
  enforce_security_group_inbound_rules_on_private_link_traffic = "off"
}
resource "aws_lb_target_group" "api" {
  name        = "${local.name}-api"
  vpc_id      = aws_vpc.main.id
  target_type = "ip"
  port        = 8080
  protocol    = "TLS"
  health_check {
    protocol = "HTTPS"
    path     = "/health/ready"
  }
}
resource "aws_lb_listener" "api" {
  load_balancer_arn = aws_lb.api.arn
  port              = 443
  protocol          = "TLS"
  ssl_policy        = "ELBSecurityPolicy-TLS13-1-2-2021-06"
  certificate_arn   = aws_acm_certificate_validation.tls.certificate_arn
  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.api.arn
  }
}
resource "aws_vpc_endpoint_service" "agent" {
  acceptance_required        = true
  network_load_balancer_arns = [aws_lb.api.arn]
  allowed_principals         = ["arn:aws:iam::266092630715:root"]
}
output "endpoint_service_name" { value = aws_vpc_endpoint_service.agent.service_name }
resource "aws_route53_record" "web" {
  zone_id = var.zone_id
  name    = var.web_domain
  type    = "A"
  alias {
    name                   = aws_lb.web.dns_name
    zone_id                = aws_lb.web.zone_id
    evaluate_target_health = true
  }
}
resource "aws_route53_zone" "private" {
  name = var.api_domain
  vpc { vpc_id = aws_vpc.main.id }
}
resource "aws_route53_record" "api" {
  zone_id = aws_route53_zone.private.zone_id
  name    = var.api_domain
  type    = "A"
  alias {
    name                   = aws_lb.api.dns_name
    zone_id                = aws_lb.api.zone_id
    evaluate_target_health = true
  }
}
resource "aws_wafv2_web_acl" "web" {
  name  = local.name
  scope = "REGIONAL"
  default_action {
    allow {}
  }
  rule {
    name     = "rate-limit"
    priority = 1
    action {
      block {}
    }
    statement {
      rate_based_statement {
        limit              = 1000
        aggregate_key_type = "IP"
      }
    }
    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "RateLimit"
      sampled_requests_enabled   = false
    }
  }
  visibility_config {
    cloudwatch_metrics_enabled = true
    metric_name                = "AgrosWeb"
    sampled_requests_enabled   = false
  }
}
resource "aws_wafv2_web_acl_association" "web" {
  resource_arn = aws_lb.web.arn
  web_acl_arn  = aws_wafv2_web_acl.web.arn
}
