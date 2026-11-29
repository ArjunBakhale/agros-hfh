locals {
  name  = "agros-${var.environment}"
  zones = { for i, id in var.az_ids : id => i }
}
resource "aws_vpc" "main" {
  cidr_block           = "10.47.0.0/16"
  enable_dns_hostnames = true
  enable_dns_support   = true
  lifecycle {
    precondition {
      condition     = length(distinct(var.az_ids)) >= 2 && (var.region != "us-east-1" || contains(var.az_ids, "use1-az1"))
      error_message = "Supply at least two physical AZ IDs including the LiveKit-supported zone."
    }
  }
}
resource "aws_internet_gateway" "igw" { vpc_id = aws_vpc.main.id }
resource "aws_subnet" "public" {
  for_each             = local.zones
  vpc_id               = aws_vpc.main.id
  availability_zone_id = each.key
  cidr_block           = cidrsubnet(aws_vpc.main.cidr_block, 8, 0 + each.value)
}
resource "aws_subnet" "app" {
  for_each             = local.zones
  vpc_id               = aws_vpc.main.id
  availability_zone_id = each.key
  cidr_block           = cidrsubnet(aws_vpc.main.cidr_block, 8, 64 + each.value)
}
resource "aws_subnet" "db" {
  for_each             = local.zones
  vpc_id               = aws_vpc.main.id
  availability_zone_id = each.key
  cidr_block           = cidrsubnet(aws_vpc.main.cidr_block, 8, 128 + each.value)
}
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id
  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.igw.id
  }
}
resource "aws_route_table_association" "public" {
  for_each       = local.zones
  subnet_id      = aws_subnet.public[each.key].id
  route_table_id = aws_route_table.public.id
}
locals { nat_zones = toset(var.multi_az ? var.az_ids : slice(var.az_ids, 0, 1)) }
resource "aws_eip" "nat" {
  for_each = local.nat_zones
  domain   = "vpc"
}
resource "aws_nat_gateway" "nat" {
  for_each      = local.nat_zones
  allocation_id = aws_eip.nat[each.key].id
  subnet_id     = aws_subnet.public[each.key].id
  depends_on    = [aws_internet_gateway.igw]
}
resource "aws_route_table" "app" {
  for_each = local.zones
  vpc_id   = aws_vpc.main.id
  route {
    cidr_block     = "0.0.0.0/0"
    nat_gateway_id = aws_nat_gateway.nat[var.multi_az ? each.key : var.az_ids[0]].id
  }
}
resource "aws_route_table_association" "app" {
  for_each       = local.zones
  subnet_id      = aws_subnet.app[each.key].id
  route_table_id = aws_route_table.app[each.key].id
}
resource "aws_security_group" "sg" {
  for_each = toset(["alb", "nlb", "web", "api", "worker", "db", "migration"])
  name     = "${local.name}-${each.key}"
  vpc_id   = aws_vpc.main.id
}
locals {
  flows = {
    alb_web      = { src = "alb", dst = "web", port = 3000 }
    nlb_api      = { src = "nlb", dst = "api", port = 8080 }
    web_nlb      = { src = "web", dst = "nlb", port = 443 }
    api_db       = { src = "api", dst = "db", port = 5432 }
    worker_db    = { src = "worker", dst = "db", port = 5432 }
    migration_db = { src = "migration", dst = "db", port = 5432 }
  }
}
resource "aws_vpc_security_group_ingress_rule" "flow" {
  for_each                     = local.flows
  security_group_id            = aws_security_group.sg[each.value.dst].id
  referenced_security_group_id = aws_security_group.sg[each.value.src].id
  ip_protocol                  = "tcp"
  from_port                    = each.value.port
  to_port                      = each.value.port
}
resource "aws_vpc_security_group_egress_rule" "flow" {
  for_each                     = local.flows
  security_group_id            = aws_security_group.sg[each.value.src].id
  referenced_security_group_id = aws_security_group.sg[each.value.dst].id
  ip_protocol                  = "tcp"
  from_port                    = each.value.port
  to_port                      = each.value.port
}
resource "aws_vpc_security_group_ingress_rule" "https" {
  security_group_id = aws_security_group.sg["alb"].id
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  cidr_ipv4         = "0.0.0.0/0"
}
resource "aws_vpc_security_group_egress_rule" "aws_https" {
  for_each          = toset(["web", "api", "worker", "migration"])
  security_group_id = aws_security_group.sg[each.key].id
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  cidr_ipv4         = "0.0.0.0/0"
}
