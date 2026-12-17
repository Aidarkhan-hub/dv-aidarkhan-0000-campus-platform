output "public_ip" {
  description = "Elastic IP of the ingress (k3s server)."
  value       = aws_eip.server.public_ip
}

output "app_url" {
  description = "The app through Traefik ingress."
  value       = "http://${aws_eip.server.public_ip}/"
}

output "grafana_url" {
  description = "Grafana (admin password: SSM parameter <prefix>/grafana/admin_password)."
  value       = "http://${aws_eip.server.public_ip}/grafana/"
}

output "vpc_id" {
  description = "VPC id."
  value       = aws_vpc.main.id
}

output "vpc_cidr" {
  description = "VPC CIDR from the variant."
  value       = aws_vpc.main.cidr_block
}

output "subnets" {
  description = "Public / private subnet ids and CIDRs."
  value = {
    public  = { id = aws_subnet.public.id, cidr = aws_subnet.public.cidr_block }
    private = { id = aws_subnet.private.id, cidr = aws_subnet.private.cidr_block }
  }
}

output "server_instance_id" {
  description = "Use with: aws ssm start-session --target <id>"
  value       = aws_instance.server.id
}

output "agent_private_ips" {
  description = "Private IPs of the agents (not reachable from the internet)."
  value       = aws_instance.agent[*].private_ip
}

output "ecr_repository_url" {
  description = "Push images here (tags: git SHA and semver, never latest)."
  value       = aws_ecr_repository.app.repository_url
}

output "backup_bucket" {
  description = "Database backups bucket (lifecycle = variant retention)."
  value       = aws_s3_bucket.backups.bucket
}

output "files_bucket" {
  description = "Attachments bucket."
  value       = aws_s3_bucket.files.bucket
}

output "github_actions_role_arn" {
  description = "Put into the GitHub repo variable AWS_ROLE_ARN."
  value       = aws_iam_role.github_actions.arn
}

output "ssm_secret_names" {
  description = "Secret placeholders to fill with scripts/seed-secrets.sh."
  value       = [for p in aws_ssm_parameter.secret : p.name]
}
