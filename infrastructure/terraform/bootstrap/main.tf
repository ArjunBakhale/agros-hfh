terraform {
  required_version = ">= 1.10, < 2.0"
  required_providers { aws = { source = "hashicorp/aws", version = "~> 6.0" } }
}
variable "state_bucket" { type = string }
variable "region" {
  type    = string
  default = "us-east-1"
}
provider "aws" { region = var.region }
resource "aws_s3_bucket" "state" {
  bucket = var.state_bucket
  lifecycle { prevent_destroy = true }
}
resource "aws_s3_bucket_versioning" "state" {
  bucket = aws_s3_bucket.state.id
  versioning_configuration { status = "Enabled" }
}
resource "aws_s3_bucket_server_side_encryption_configuration" "state" {
  bucket = aws_s3_bucket.state.id
  rule {
    apply_server_side_encryption_by_default { sse_algorithm = "AES256" }
  }
}
resource "aws_s3_bucket_public_access_block" "state" {
  bucket                  = aws_s3_bucket.state.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}
resource "aws_iam_openid_connect_provider" "github" {
  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
}
output "github_oidc_arn" { value = aws_iam_openid_connect_provider.github.arn }

variable "new_dns_zone" {
  description = "Optional delegated public zone for an account without existing DNS."
  type        = string
  default     = null
}
resource "aws_route53_zone" "pilot" {
  count = var.new_dns_zone == null ? 0 : 1
  name  = var.new_dns_zone
}
output "dns_delegation" { value = aws_route53_zone.pilot[*].name_servers }
output "dns_zone_ids" { value = aws_route53_zone.pilot[*].zone_id }
