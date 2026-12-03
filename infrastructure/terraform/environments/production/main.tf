terraform {
  required_version = ">= 1.10, < 2.0"
  backend "s3" {}
  required_providers { aws = { source = "hashicorp/aws", version = "~> 6.0" } }
}
provider "aws" { region = var.region }
variable "environment" {
  type    = string
  default = "production"
}
variable "region" {
  type    = string
  default = "us-east-1"
}
variable "az_ids" {
  type = list(string)
}
variable "web_domain" {
  type = string
}
variable "api_domain" {
  type = string
}
variable "zone_id" {
  type = string
}
variable "image_digests" {
  type    = map(string)
  default = {}
}
variable "services_enabled" {
  type    = bool
  default = false
}
variable "multi_az" {
  type    = bool
  default = true
}
variable "deletion_protection" {
  type    = bool
  default = true
}
variable "backup_days" {
  type    = number
  default = 35
}
variable "github_oidc_arn" {
  type = string
}
variable "bedrock_resources" {
  type    = set(string)
  default = []
}
variable "github_repo" {
  type    = string
  default = "ArjunBakhale/agros-hfh"
}
module "platform" {
  source              = "../../modules/platform"
  environment         = var.environment
  region              = var.region
  az_ids              = var.az_ids
  web_domain          = var.web_domain
  api_domain          = var.api_domain
  zone_id             = var.zone_id
  image_digests       = var.image_digests
  services_enabled    = var.services_enabled
  multi_az            = var.multi_az
  deletion_protection = var.deletion_protection
  backup_days         = var.backup_days
  github_oidc_arn     = var.github_oidc_arn
  bedrock_resources   = var.bedrock_resources
  github_repo         = var.github_repo
}
output "endpoint_service_name" { value = module.platform.endpoint_service_name }
output "deployment_role" { value = module.platform.deployment_role }

output "migration_network" { value = module.platform.migration_network }
