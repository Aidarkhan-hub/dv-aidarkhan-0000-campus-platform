# Cost estimate and teardown

Region `eu-central-1`, on-demand prices. The account is on the AWS Free plan, which only allows
free-tier-eligible types (t3.micro/small, c7i-flex.large, m7i-flex.large, ...): that is why the server is
an m7i-flex.large (see PR #13). **Re-check them in the AWS Pricing Calculator**
(https://calculator.aws) and paste your saved estimate link here: _link_.

| Item | Qty | Approx. $/month (24×7) |
|---|---|---|
| EC2 m7i-flex.large (k3s server, Free-plan eligible, 8 GiB) | 1 | ~82 (covered by Free-plan credits) |
| EC2 c7i-flex.large (private data agent: MySQL + ClickHouse) | 1 | ~78 |
| EBS gp3 30 GB root volumes | 2 | ~5.7 |
| Public IPv4 address (Elastic IP) | 1 | ~3.7 |
| S3 (backups + files, < 1 GB) | 2 buckets | < 0.1 |
| ECR (< 2 GB of images) | 1 repo | ~0.2 |
| SSM Parameter Store (standard) | ~8 params | 0 |
| Data transfer out (< 1 GB) | | ~0 |
| **Total** | | **≈ $110/month ≈ $0.15/hour on-demand; paid from Free-plan credits** |

Not used on purpose: NAT Gateway (~$32 + data), EKS control plane (~$73), ALB (~$18),
RDS (not allowed), Secrets Manager ($0.40/secret).

How the bill stays low:

- Budget `dv-aidarkhan-doyanbay-1102-monthly` with e-mail alerts at 50/80/100 %
  (`infra/terraform/budget.tf`), plus Free Tier usage alerts in Billing preferences.
- Work in sessions: `terraform apply` → work → `terraform destroy`. Because everything is
  code, the platform comes back in about 10 minutes (the last deployed tag is redeployed automatically).

## Teardown log

| When | What | Proof |
|---|---|---|
| _date_ | `terraform destroy` (all resources) | _paste the "Destroy complete! Resources: N destroyed." line_ |
| _date_ | state bucket `dv-aidarkhan-doyanbay-1102-tfstate` emptied and deleted | `aws s3 rb s3://dv-aidarkhan-doyanbay-1102-tfstate --force` |
| _date_ | SSM parameters gone (Terraform), CloudWatch log groups (if any) | `aws ssm get-parameters-by-path --path /dv-aidarkhan-doyanbay-1102` → empty |
