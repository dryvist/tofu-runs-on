module "runs_on" {
  source  = "runs-on/runs-on/aws//modules/flex"
  version = "3.8.1"

  # Required. Runtime credentials and license data are supplied to the
  # Terrakube workspace from OpenBao (see CLAUDE.md).
  github_organization = var.github_organization
  license_key         = var.license_key
  email               = var.email
  vpc_id              = aws_vpc.runs_on.id
  public_subnet_ids   = aws_subnet.public[*].id

  # Required in v3 (flex submodule)
  app_size             = var.app_size
  app_budget_daily_usd = var.app_budget_daily_usd

  # Standby: the control plane is scaled to zero and picks up no jobs.
  maintenance_mode         = var.standby
  enable_default_dashboard = false

  # v3 ingress hardening — managed WAF + admin-route gating
  # In standby webhooks_closed blocks the webhook route, so the ACL is attached only while running.
  enable_waf          = var.enable_waf && !var.standby
  enable_admin_routes = var.enable_admin_routes

  # v3 optional runner capability — Bedrock model access from CI
  enable_bedrock = var.enable_bedrock

  # Non-default overrides
  logger_level        = "info"
  log_retention_days  = 30
  cost_allocation_tag = "runs-on"
  tags                = local.common_tags

  # OTEL — Cribl.Cloud Free endpoint
  otel_exporter_endpoint = var.otel_exporter_endpoint
  otel_exporter_headers  = var.otel_exporter_headers

  # Alert routing — email is always set, Slack webhook is optional
  alert_slack_webhook_url = var.alert_slack_webhook_url
}

# In standby nothing reads the webhooks: API Gateway answers all but about one
# request per 100 seconds with 429, before the Lambda function and the queue.
# The provider drops a limit of 0, so these are the smallest values that hold.
resource "aws_api_gateway_method_settings" "webhooks_closed" {
  count       = var.standby ? 1 : 0
  rest_api_id = regex("^https://([^.]+)", module.runs_on.ingress.url)[0]
  stage_name  = "prod"
  method_path = "github/webhooks/POST"

  settings {
    logging_level          = "OFF"
    metrics_enabled        = true
    throttling_rate_limit  = 0.01
    throttling_burst_limit = 1
  }
}

# The module no longer has a GitHub Apps setup function. Its log group stays in
# the account, because logs are kept.
removed {
  from = module.runs_on.module.control_plane.aws_cloudwatch_log_group.github_apps_setup_lambda

  lifecycle {
    destroy = false
  }
}
