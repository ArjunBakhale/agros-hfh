mock_provider "aws" {}
variables {
  az_ids           = ["use1-az1", "use1-az2"]
  github_oidc_arn  = "arn:aws:iam::123456789012:oidc-provider/token.actions.githubusercontent.com"
  web_domain       = "web.staging.example.test"
  api_domain       = "api.staging.example.test"
  zone_id          = "Z1234567890"
  services_enabled = true
  image_digests = {
    api    = "sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
    web    = "sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
    worker = "sha256:cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc"
  }
}
run "enabled_staging_services" {
  command = plan
}
