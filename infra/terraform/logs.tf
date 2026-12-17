# Only for logging_stack = cloud-logging-fluentbit: pod logs land here.
resource "aws_cloudwatch_log_group" "pods" {
  count             = var.logging_stack == "cloud-logging-fluentbit" ? 1 : 0
  name              = "/${local.p}/pods"
  retention_in_days = 14
}
