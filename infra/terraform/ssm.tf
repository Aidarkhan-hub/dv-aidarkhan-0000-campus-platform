# Secret PLACEHOLDERS. Terraform creates the parameters; the real values are set
# outside Terraform by scripts/seed-secrets.sh (or the console) and are never in
# git or in the Terraform state (ignore_changes on value).
locals {
  db_superuser = var.db_engine == "postgresql" ? "db/postgres_password" : "db/root_password"
  secret_names = concat(
    [
      local.db_superuser,
      "db/admin_password",
      "db/app_rw_password",
      "db/app_ro_password",
      "app/secret_key",
      "grafana/admin_password",
      "k3s/node-token",
    ],
    var.clickhouse_required ? ["clickhouse/password"] : [],
  )
}

resource "aws_ssm_parameter" "secret" {
  for_each    = toset(local.secret_names)
  name        = "${local.ssm_path}/${each.value}"
  description = "Managed by Terraform as a placeholder; value set by scripts/seed-secrets.sh"
  type        = "SecureString"
  value       = "PLACEHOLDER-set-by-seed-secrets"

  lifecycle {
    ignore_changes = [value]
  }
}

# Which image tag is deployed. CD writes it; a fresh cluster redeploys it on boot.
resource "aws_ssm_parameter" "deploy_tag" {
  name  = "${local.ssm_path}/deploy/current_tag"
  type  = "String"
  value = "none"

  lifecycle {
    ignore_changes = [value]
  }
}

resource "aws_ssm_parameter" "ecr_repo" {
  name  = "${local.ssm_path}/deploy/ecr_repository"
  type  = "String"
  value = aws_ecr_repository.app.repository_url
}
