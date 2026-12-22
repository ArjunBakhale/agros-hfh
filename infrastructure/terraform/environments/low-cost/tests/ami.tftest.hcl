mock_provider "aws" {
  mock_data "aws_caller_identity" {
    override_during = plan
    defaults        = { arn = "arn:aws:sts::123456789012:assumed-role/agros-pilot-provisioner/test" }
  }
  mock_data "aws_ssm_parameter" {
    override_during = plan
    defaults        = { value = "ami-0123456789abcdef0" }
  }
  mock_resource "aws_iam_role" {
    defaults = { arn = "arn:aws:iam::123456789012:role/mock-role" }
  }
  mock_resource "aws_iam_policy" {
    defaults = { arn = "arn:aws:iam::123456789012:policy/mock-policy" }
  }
}

variables {
  account_id            = "123456789012"
  budget_email          = "operator@example.com"
  provisioner_role_name = "agros-pilot-provisioner"
  enable_host           = true
  bedrock_resources     = ["arn:aws:bedrock:us-east-1::foundation-model/amazon.nova-micro-v1:0"]
}

run "seed_mock_host_state" {
  command = apply
}

run "latest_ami_update_preserves_host" {
  command = plan

  override_data {
    target          = data.aws_ssm_parameter.ami[0]
    override_during = plan
    values          = { value = "ami-0123456789abcdef1" }
  }

  assert {
    condition     = aws_instance.host[0].ami == "ami-0123456789abcdef0"
    error_message = "A newer AMI must not replace the existing host and delete its root volume."
  }
}
