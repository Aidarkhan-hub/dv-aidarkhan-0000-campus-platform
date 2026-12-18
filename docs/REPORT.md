# CSS4003 · Final Project Report — Library books campus platform

> Draft. Every `📎` marks evidence to paste (a screenshot, command output or link) before exporting to PDF.
> The command that produces each piece of evidence is given next to it.

| | |
|---|---|
| Student | Aidarkhan, _student ID_ |
| Repository | https://github.com/Aidarkhan-hub/dv-aidarkhan-doyanbay-1102-campus-platform |
| Final commit / tag | `final` → 📎 `git rev-parse final` |
| Track | AWS (own account 263860684392, Free plan), region eu-central-1 |
| Demo video | 📎 link |
| Live URL (if still running) | http://18.192.251.166/ (Grafana: http://18.192.251.166/grafana/) |

## 0. My variant

| Field | My value | Where it is applied |
|---|---|---|
| theme | Library books | [`k8s/app/configmap.yaml`](../k8s/app/configmap.yaml) `APP_NAME`; README title; 📎 screenshot of `/` |
| resource_prefix | dv-aidarkhan-doyanbay-1102 | every name: [`infra/terraform`](../infra/terraform), [`k8s/`](../k8s); 📎 `kubectl get all -A \| grep dv-aidarkhan-doyanbay-1102` |
| vpc_cidr | 10.42.0.0/16 | [`variant.auto.tfvars.json`](../infra/terraform/variant.auto.tfvars.json) → `network.tf`; 📎 `terraform output vpc_cidr subnets` |
| db_engine | postgresql | [`k8s/db-postgresql/`](../k8s/db-postgresql) |
| clickhouse_required | no | not rendered (`k8s/clickhouse/` would appear with `yes`) |
| cluster | k3s-2-nodes | [`compute.tf`](../infra/terraform/compute.tf); 📎 `kubectl get nodes -o wide` |
| logging_stack | loki-alloy | [`k8s/platform/30-loki.yaml`](../k8s/platform/30-loki.yaml), [`31-alloy.yaml`](../k8s/platform/31-alloy.yaml) |
| password_min_length | 14 | DB [`statefulset.yaml`](../k8s/db-postgresql/statefulset.yaml) `passwordcheck.min_password_length`; app config; [`ci/password-policy.env`](../ci/password-policy.env) |
| password_require_symbol | yes | app `PASSWORD_REQUIRE_SYMBOL`; CI gate; `scripts/gen_password.py` |
| hpa_cpu_target | 60 | [`k8s/app/hpa.yaml`](../k8s/app/hpa.yaml) |
| alert_error_rate_pct | 2 | [`k8s/monitoring/alert-rules.yaml`](../k8s/monitoring/alert-rules.yaml) `AppHighErrorRate` |
| alert_p95_ms | 500 | same file, `AppHighLatencyP95` (> 0.5 s) |
| backup_cron_utc | 15 2 * * * | [`backup-cronjob.yaml`](../k8s/db-postgresql/backup-cronjob.yaml) |
| backup_retention_days | 14 | [`s3.tf`](../infra/terraform/s3.tf) lifecycle rule; 📎 `aws s3api get-bucket-lifecycle-configuration --bucket dv-aidarkhan-doyanbay-1102-backups` |

## 1. Architecture

See the diagram in the [README](../README.md#architecture).

Users reach a single Elastic IP on the k3s server, where Traefik serves only ports 80
and 443. The server runs the control plane, ingress, monitoring and logging, and acts
as the NAT for the private subnet. The k3s agent in the private subnet hosts PostgreSQL
(StatefulSet + PVC) and app replicas. It has no public IP, and the DB is reachable
only inside the cluster through a NetworkPolicy. Images come from ECR, secrets from
SSM Parameter Store (External Secrets), and backups go to S3, all through the nodes'
instance role. CI/CD uses GitHub OIDC and deploys through SSM Run Command, so neither
SSH nor the Kubernetes API is exposed.

## 2. Linux operations

- Scripts: [`ops/backup.sh`](../ops/backup.sh), [`ops/restore.sh`](../ops/restore.sh), [`ops/healthcheck.sh`](../ops/healthcheck.sh). All use `set -euo pipefail`, print usage on `-h`, and return non-zero exit codes on failure (2 = usage).
- Schedule (`15 2 * * *` UTC): CronJob [`dv-aidarkhan-doyanbay-1102-db-backup`](../k8s/db-postgresql/backup-cronjob.yaml). 📎 `kubectl -n dv-aidarkhan-doyanbay-1102 get cronjob,jobs`
- VM bootstrap: cloud-init [`server.sh.tftpl`](../infra/terraform/templates/server.sh.tftpl) / [`agent.sh.tftpl`](../infra/terraform/templates/agent.sh.tftpl) → [`ops/bootstrap-node.sh`](../ops/bootstrap-node.sh)
- Evidence: 📎 `ops/healthcheck.sh -k http://127.0.0.1` output; 📎 `ops/backup.sh -h; echo $?`

## 3. Git workflow

- Branch protection: 📎 screenshot of Settings → Branches (PR required, required checks, no force-push)
- PRs: 📎 link `…/pulls?q=is:pr+is:merged` (count ≥ 8, over several days)
- Releases: 📎 links to v0.1.0, v0.2.0, v0.3.0 (and v1.0.0) + [CHANGELOG.md](../CHANGELOG.md)
- gitleaks on full history: 📎 CI job "gate: gitleaks" log (`no leaks found`)

## 4. Cloud & network

- VPC / subnets with `10.42.0.0/16`: 📎 `terraform output vpc_cidr subnets`
- Firewall rules: see the table in [ADR 0005](adr/0005-nat-instance-and-ssm-instead-of-ssh.md)
- DB not public: 📎 `nc -vz -w 5 <public_ip> 5432` → timed out; the agent has no public IP (`terraform output agent_private_ips`)
- No keys on VMs: 📎 on a node, `aws sts get-caller-identity` → `assumed-role/dv-aidarkhan-doyanbay-1102-node-role/i-…`; `ls ~/.aws` → none

## 5. Docker & registry

- Dockerfile: multi-stage, non-root (uid 10001). Final image size 📎 (CI job summary). Runs as 📎 `uid=10001(app)`
- Registry: 📎 `aws ecr describe-images --repository-name dv-aidarkhan-doyanbay-1102-campus-app --query 'imageDetails[].[imageTags,imageDigest]'` (SHA and semver tags, same digest; immutable tags, no `latest`)
- compose: 📎 `docker compose up` + `curl localhost:8000/readyz`

## 6. Orchestration

- Cluster: 📎 `kubectl get nodes -o wide`
- Manifests: [`k8s/`](../k8s)
- 📎 `kubectl get deploy,svc,ingress,hpa,pvc -A`
- Probes and limits: [`deployment.yaml`](../k8s/app/deployment.yaml) (startup/liveness `/healthz`, readiness `/readyz`, requests 100m/128Mi, limits 500m/256Mi)
- HPA at 60 %: 📎 `kubectl -n dv-aidarkhan-doyanbay-1102 get hpa -w` before/after `ops/load-test.sh -c 50 -d 240 http://<ip>`
- Node drill: 📎 `ops/node-drill.sh` output (pods move to the agent) + `ops/load-test.sh` with 0 failed requests
- Rolling update with zero errors + rollback: 📎 `ops/load-test.sh -d 180` running during a deploy (`RESULT: 0 failed requests`), then `ops/rollback.sh` + `kubectl rollout history`

## 7. Database: roles, policy, backups

- PostgreSQL 18, StatefulSet `dv-aidarkhan-doyanbay-1102-db` on the private agent, PVC 5 Gi (local-path)
- Roles: [`db/postgresql/roles.sql`](../db/postgresql/roles.sql), [`schema.sql`](../db/postgresql/schema.sql). 📎 `ops/db-privileges-check.sh` (app_ro INSERT denied, app_rw DROP denied)
- DB password policy: `passwordcheck.min_password_length=14` + symbol rule in `gen_password.py`. 📎 `CREATE ROLE … PASSWORD 'Short1!'` → `ERROR: password is too short`
- `/api/admin/check-password`: 📎 CI job "gate: password policy"
- Backups in S3: 📎 `aws s3 ls s3://dv-aidarkhan-doyanbay-1102-backups/postgresql/campus/ --recursive`; retention 14 days (lifecycle)
- Restore test: 📎 count rows → `DELETE FROM items` → `ops/restore.sh latest` → count again
- ClickHouse: not required by my variant

## 8. Secret management

- Where: 📎 SSM console, `/dv-aidarkhan-doyanbay-1102/*` SecureString (values hidden)
- How they reach pods: External Secrets ([`k8s/secrets/`](../k8s/secrets)), node instance role; 📎 `kubectl get externalsecret -A` (SecretSynced)
- Rotation: 📎 `ops/rotate-secret.sh app_rw` output (SSM version n+1, app healthy)
- Nothing in git/images: 📎 gitleaks job; 📎 `docker history --no-trunc <image>` (no secrets)

## 9. Security checks (CI gates)

| Gate | Tool | Workflow file | Blocking? |
|---|---|---|---|
| Secrets | gitleaks 8.30 (full history) | [ci.yml](../.github/workflows/ci.yml) `gitleaks` | yes (required check) |
| Image | Trivy, HIGH/CRITICAL, fixed only | ci.yml `image` | yes |
| Dependencies | pip-audit `--strict` | ci.yml `pip-audit` | yes |
| IaC | trivy config (Terraform, k8s, Dockerfile) + terraform validate + kubeconform | ci.yml `iac` | yes |
| Password policy | `scripts/check-password-policy.sh` against the running app | ci.yml `password-policy` | yes |

- Blocked PR and its fix: 📎 link to the PR (e.g. a vulnerable pin in requirements.txt → pip-audit red → fix commit → green)
- Accepted exceptions: [`.trivyignore.yaml`](../.trivyignore.yaml): AWS-0132 (SSE-S3 instead of a KMS CMK, for cost) and KSV-0109 (a false positive on key names)

## 10. Monitoring

- Prometheus targets: 📎 Status → Targets (app ×2, postgres-exporter, node-exporter ×2, kube-state-metrics)
- Dashboard: [`campus-platform.json`](../k8s/monitoring/dashboards/campus-platform.json) 📎 screenshot
- Alert rules: [`alert-rules.yaml`](../k8s/monitoring/alert-rules.yaml): AppHighErrorRate (> 2 %), AppHighLatencyP95 (> 500 ms), AppPodRestarting, AppNoReplicasAvailable, DatabaseDown, DatabaseBackupMissing, NodeDiskAlmostFull, NodeHighMemory
- Alert fired on purpose: 📎 `ops/alert-drill.sh errors http://<ip>` → AppHighErrorRate firing (screenshot)

## 11. Logging

- Loki + Alloy, retention 7 days (why: [ADR 0002](adr/0002-logging-loki-alloy.md))
- One request_id: `curl -si http://<ip>/api/items -H 'x-request-id: demo-123'`, then in Grafana Explore:
  `{namespace="dv-aidarkhan-doyanbay-1102"} | json | request_id="demo-123"` 📎

## 12. CI/CD

- Workflows: [ci](../.github/workflows/ci.yml), [cd](../.github/workflows/cd.yml), [release](../.github/workflows/release.yml), [rollback](../.github/workflows/rollback.yml)
- Runs: 📎 a PR run, a main deploy run, a tag release run waiting for approval → approved
- Rollback: 📎 rollback workflow run, or `ops/rollback.sh`
- Cloud auth: GitHub OIDC → `dv-aidarkhan-doyanbay-1102-github-actions` ([github_oidc.tf](../infra/terraform/github_oidc.tf)); no AWS keys in GitHub secrets

## 13. Infrastructure as code

- Layout: [`infra/terraform/`](../infra/terraform): `network.tf`, `security.tf`, `compute.tf`, `iam.tf`, `github_oidc.tf`, `ecr.tf`, `s3.tf`, `ssm.tf`, `budget.tf`, `outputs.tf`
- Clean plan after apply: 📎 `terraform plan` → `No changes.`
- Destroy + apply from zero: 📎 `terraform destroy` → `terraform apply` → `scripts/seed-secrets.sh` → app back (recording)
- State: S3 bucket `dv-aidarkhan-doyanbay-1102-tfstate` (versioned, encrypted, native S3 locking); never in git (`.gitignore`)

## 14. Decisions (ADRs)

| # | Decision | Alternatives considered | Why |
|---|---|---|---|
| [0001](adr/0001-k3s-on-ec2.md) | k3s on 2 EC2 (public server, private agent) | EKS, kind | cost; DB on a private node |
| [0002](adr/0002-logging-loki-alloy.md) | Loki + Alloy, 7-day retention | Fluent Bit → CloudWatch, OpenSearch | in Grafana, free, light |
| [0003](adr/0003-secrets-ssm-external-secrets.md) | SSM Parameter Store + External Secrets | Secrets Manager, sealed-secrets, CI sync job | free tier, automatic sync, rotation |
| [0004](adr/0004-backup-strategy.md) | pg_dump CronJob → S3 + lifecycle | EBS snapshots, WAL/PITR | simple, portable, tested restore |
| [0005](adr/0005-nat-instance-and-ssm-instead-of-ssh.md) | NAT on server, SSM instead of SSH | NAT Gateway, bastion | ~$32/month saved, no open SSH |
| [0006](adr/0006-cicd-oidc-ssm.md) | OIDC + SSM Run Command deploys | kubeconfig in CI, self-hosted runner | no long-lived keys, private API |

## 15. Cost and teardown

- Estimate: [docs/cost.md](cost.md) (≈ $62/month 24×7). 📎 Pricing Calculator link
- Destroyed: 📎 `terraform destroy` output and date

## 15a. Incidents during the first deployment (found and fixed)

Real problems hit on the first `terraform apply` / first deploys, each fixed in its own PR:

| # | Symptom | Root cause (how I found it) | Fix |
|---|---|---|---|
| 1 | `terraform apply`: *instance type is not eligible for Free Tier* | Account is on the AWS Free plan; `describe-instance-types --filters free-tier-eligible=true` | server → m7i-flex.large ([#13](https://github.com/Aidarkhan-hub/dv-aidarkhan-doyanbay-1102-campus-platform/pull/13)) |
| 2 | Pods got 10.42.0.x IPs, helm-install jobs crash-looping | k3s default pod CIDR 10.42.0.0/16 = our VPC CIDR (`kubectl get pods -o wide`) | `--cluster-cidr 172.20.0.0/16 --service-cidr 172.21.0.0/16`, VMs re-created ([#14](https://github.com/Aidarkhan-hub/dv-aidarkhan-doyanbay-1102-campus-platform/pull/14)) |
| 3 | CD: *Not authorized to perform sts:AssumeRoleWithWebIdentity* | CloudTrail showed the new OIDC subject `repo:owner@<id>/name@<id>:...` | trust policy accepts both forms ([#17](https://github.com/Aidarkhan-hub/dv-aidarkhan-doyanbay-1102-campus-platform/pull/17)) |
| 4 | deploy.sh: kustomize *cycle detected* | overlay lived inside the base it referenced | overlay moved to `/opt/platform/.deploy` ([#18](https://github.com/Aidarkhan-hub/dv-aidarkhan-doyanbay-1102-campus-platform/pull/18)) |
| 5 | next deploy still used the old overlay | bash kept executing the old copy of deploy.sh while git replaced it | deploy.sh re-execs itself after checkout ([#19](https://github.com/Aidarkhan-hub/dv-aidarkhan-doyanbay-1102-campus-platform/pull/19)) |
| 6 | Prometheus target for Grafana DOWN | Grafana serves under `/grafana` (sub-path) | ServiceMonitor path `/grafana/metrics` ([#24](https://github.com/Aidarkhan-hub/dv-aidarkhan-doyanbay-1102-campus-platform/pull/24)) |

## 16. Reflection

- Hardest: the network/identity details that only show up in a real cloud (CIDR overlap, OIDC subject format) - see 15a. 📎 _add your own words_ (e.g. least privilege for app_rw: the app wanted to create
  its own tables, so the schema moved to admin and app_rw lost CREATE)
- Next with more time: per-pod IAM roles, Loki on S3, HTTPS with cert-manager, PITR backups, a separate staging namespace
