# Library books — campus platform in production

**CSS4003 DevOps 2 final project, "My Service in Production"** — Aidarkhan
(`dv-aidarkhan-doyanbay-1102`, AWS track).

> ⚠️ The values in [`variant.env`](variant.env) are placeholders until the
> instructor's variant is filled in. Every place that depends on the variant is
> generated from that one file by `scripts/render-variant.sh`. See [Variant](#variant).

A small FastAPI service (`campus-app`, from the course template) and everything
needed to run it in production on AWS. That covers a Terraform-built VPC and k3s
cluster, a self-hosted PostgreSQL with least-privilege roles and S3 backups,
credentials kept in SSM Parameter Store and synced by External Secrets,
Prometheus and Grafana with alerts, Loki and Alloy logging, and GitHub Actions
CI/CD with security gates.

| | |
|---|---|
| App | `http://<public_ip>/` (`terraform output app_url`) |
| Grafana | `http://<public_ip>/grafana/` → dashboard **dv-aidarkhan-doyanbay-1102 - campus platform** |
| Demo video | _link here_ |
| Report | [docs/REPORT.md](docs/REPORT.md) |

## Architecture

```mermaid
flowchart LR
  user([Users]) -->|HTTP 80/443 only| eip[Elastic IP]
  dev([Developer]) -->|PR| gh[GitHub]
  subgraph aws[AWS eu-central-1]
    subgraph vpc["VPC 10.42.0.0/16 (variant vpc_cidr)"]
      subgraph pub["public subnet 10.42.1.0/24"]
        server["EC2 k3s SERVER<br/>Traefik ingress · Prometheus · Grafana<br/>Loki · Alloy · External Secrets<br/>app replicas · NAT for private subnet"]
      end
      subgraph priv["private subnet 10.42.2.0/24 — no public IPs"]
        agent["EC2 k3s AGENT<br/>PostgreSQL StatefulSet + PVC<br/>postgres-exporter · backup CronJob<br/>app replicas"]
      end
    end
    ecr[(ECR<br/>SHA + semver tags)]
    ssm[(SSM Parameter Store<br/>SecureString)]
    s3b[(S3 backups<br/>lifecycle = retention)]
    s3f[(S3 files)]
  end
  eip --> server
  server <-->|cluster traffic, SG-to-SG| agent
  gh -->|OIDC role, no keys| ecr
  gh -->|SSM Run Command → ops/deploy.sh| server
  server & agent -->|instance role| ecr & ssm & s3b & s3f
```

- **Public:** only the Elastic IP of the k3s server, ports 80/443 (Traefik). No SSH:
  admin access goes through SSM Session Manager. The Kubernetes API (6443) is not exposed.
- **Private:** the k3s agent and the database. The DB is a `ClusterIP` Service,
  restricted by a NetworkPolicy, on a node with no public IP.
- **Identity:** both nodes use one instance profile (IMDSv2). There are no AWS keys
  on VMs, in pods, or in GitHub. CI assumes a role through GitHub OIDC.
- The server also acts as the NAT instance for the private subnet. This saves
  about $32/month compared with a NAT Gateway ([ADR 0005](docs/adr/0005-nat-instance-and-ssm-instead-of-ssh.md)).

## Variant

All variant values live in [`variant.env`](variant.env). `scripts/render-variant.sh`
writes them into:

| Field | Applied in |
|---|---|
| theme, item noun | `k8s/app/configmap.yaml` (`APP_NAME`, `ITEM_NOUN`), README title |
| resource_prefix | every AWS name (`infra/terraform/*.tf` via `variant.auto.tfvars.json`), every k8s name and namespace |
| vpc_cidr | `infra/terraform/variant.auto.tfvars.json` → `network.tf` |
| db_engine | `k8s/db-<engine>/` (only the chosen engine is rendered) |
| clickhouse_required | `k8s/clickhouse/` rendered only when `yes` |
| cluster | `infra/terraform/compute.tf` (server + private agent) |
| logging_stack | `k8s/platform/30-loki.yaml` + `31-alloy.yaml` (or `30-fluent-bit.yaml`) |
| password_min_length / require_symbol | DB server policy (`k8s/db-*/statefulset.yaml`), app config, CI gate (`ci/password-policy.env`) |
| hpa_cpu_target | `k8s/app/hpa.yaml` |
| alert_error_rate_pct / alert_p95_ms | `k8s/monitoring/alert-rules.yaml`, dashboard thresholds |
| backup_cron_utc | `k8s/db-*/backup-cronjob.yaml` |
| backup_retention_days | S3 lifecycle rule in `infra/terraform/s3.tf` |

Templates live in `deploy/templates/`. The rendered files in `k8s/` are committed,
and the CI job `variant-sync` fails if they are out of date.

## Deploy from zero

Prerequisites: an AWS account with an admin profile (`aws configure`), Terraform ≥ 1.9,
the AWS CLI and the Session Manager plugin, and `gh` (optional).

```bash
# 0. variant
vim variant.env && scripts/render-variant.sh && git commit -am "chore: apply my variant"

# 1. remote state bucket (once)
scripts/create-state-bucket.sh

# 2. infrastructure
cd infra/terraform
cp terraform.tfvars.example terraform.tfvars      # your e-mail for the budget; not committed
terraform init -backend-config="bucket=dv-aidarkhan-doyanbay-1102-tfstate" -backend-config="region=eu-central-1"
terraform apply
cd ../..

# 3. secrets: random values that meet the policy, straight into SSM (never printed)
scripts/seed-secrets.sh
```

On boot, the VMs install k3s (cloud-init → `ops/bootstrap-node.sh`), join the agent,
install the platform charts and apply `k8s/` (`ops/bootstrap-cluster.sh`). This takes
about 10 minutes.

```bash
# 4. GitHub: repo variables for CI/CD (no secrets needed)
gh variable set AWS_ROLE_ARN --body "$(terraform -chdir=infra/terraform output -raw github_actions_role_arn)"
gh variable set APP_URL      --body "$(terraform -chdir=infra/terraform output -raw app_url)"
# Settings → Environments: create "staging" and "production" (production: required reviewer = you)

# 5. first deploy: merge any PR to main (cd.yml), or Actions → cd → Run workflow
```

Get a shell on the cluster (there is no SSH):

```bash
aws ssm start-session --target "$(terraform -chdir=infra/terraform output -raw server_instance_id)"
sudo -i            # KUBECONFIG is preset; kubectl works
```

## Operate

| Task | Command (on the server unless noted) |
|---|---|
| Health check | `ops/healthcheck.sh -k http://127.0.0.1` (laptop: `ops/healthcheck.sh http://<ip>`) |
| Deploy a tag | `ops/deploy.sh v1.2.0` (normally done by CI) |
| **Rollback** | `ops/rollback.sh` (= `rollout undo`) or `ops/rollback.sh v1.1.0`, or **Actions → rollback → Run workflow** |
| Backup now | `kubectl -n dv-aidarkhan-doyanbay-1102 create job --from=cronjob/dv-aidarkhan-doyanbay-1102-db-backup manual-$(date +%s)` |
| Restore | `/opt/platform/ops/restore.sh latest` |
| Prove DB least privilege + policy | `/opt/platform/ops/db-privileges-check.sh` |
| Rotate a secret | `/opt/platform/ops/rotate-secret.sh app_rw` |
| Load / HPA demo, zero-downtime proof | laptop: `ops/load-test.sh -c 40 -d 180 http://<ip>` |
| Fire an alert on purpose | laptop: `ops/alert-drill.sh errors http://<ip>` |
| Node failure drill | `/opt/platform/ops/node-drill.sh` |
| Tear down | `terraform -chdir=infra/terraform destroy` |

## Troubleshooting

When the app is down, work from the outside in:

```bash
ops/healthcheck.sh http://<ip>                       # which endpoint fails? /healthz = process, /readyz = DB/storage
curl -sv http://<ip>/readyz                           # {"checks":{"db":false}} → database side
# on the server (aws ssm start-session …; sudo -i)
kubectl get nodes -o wide                              # NotReady node? → systemctl status k3s / k3s-agent
kubectl -n dv-aidarkhan-doyanbay-1102 get pods -o wide          # CrashLoopBackOff / ImagePullBackOff / Pending
kubectl -n dv-aidarkhan-doyanbay-1102 describe pod <pod>        # events: probes, pull errors, scheduling
kubectl -n dv-aidarkhan-doyanbay-1102 logs deploy/dv-aidarkhan-doyanbay-1102-app --tail=100
kubectl -n dv-aidarkhan-doyanbay-1102 logs dv-aidarkhan-doyanbay-1102-db-0 -c postgres --tail=100
kubectl -n dv-aidarkhan-doyanbay-1102 get externalsecret        # SecretSynced=False → SSM / IAM problem
kubectl -n dv-aidarkhan-doyanbay-1102 get events --sort-by=.lastTimestamp | tail -20
ss -tlnp | grep -E ':80|:443|:6443'                    # is Traefik / the API listening?
journalctl -u k3s --since "15 min ago" | tail -50      # k3s itself (agent: -u k3s-agent)
journalctl -u platform-ecr-refresh --since today       # ImagePullBackOff → ECR token refresh
cat /var/log/platform-bootstrap.log                    # first boot / cloud-init problems
```

| Symptom | Likely cause → fix |
|---|---|
| `ImagePullBackOff` | ECR pull secret expired → `ops/ecr-refresh.sh` |
| `/readyz` 503, `db:false` | DB pod down or wrong password → DB logs; `kubectl get externalsecret` |
| `CreateContainerConfigError` | Secret not synced yet → check External Secrets and SSM values (`scripts/seed-secrets.sh`) |
| Agent `NotReady` | NAT on the server → `systemctl restart platform-nat` on the server |

## Repository layout

```
app/, tests/            the service (template) + small changes: variant password policy, /api/chaos, ITEM_NOUN
variant.env             MY VARIANT - single source of truth
deploy/templates/       templates for k8s and platform charts (@@VARIANT@@ placeholders)
k8s/                    rendered manifests (Kustomize): app, db-<engine>, secrets, monitoring, platform charts
infra/terraform/        VPC, subnets, SGs, EC2 + cloud-init, IAM, ECR, S3 (+lifecycle), SSM placeholders, OIDC
db/<engine>/            roles.sql (admin / app_rw / app_ro), schema.sql, initdb hook
ops/                    backup, restore, healthcheck, deploy, rollback, rotation, drills
scripts/                render-variant, seed-secrets, password-policy gate, ssm-run
.github/workflows/      ci (gates), cd (main → staging), release (tag → production w/ approval), rollback
docs/adr/               architecture decision records
docs/                   report, cost estimate
```

## Local development

`compose.yaml` still works (unchanged from the template):

```bash
cp .env.example .env && docker compose up --build
curl localhost:8000/readyz
make test lint
```

## Documentation

- ADRs: [0001 k3s on EC2](docs/adr/0001-k3s-on-ec2.md) ·
  [0002 Loki + Alloy](docs/adr/0002-logging-loki-alloy.md) ·
  [0003 secrets via SSM + External Secrets](docs/adr/0003-secrets-ssm-external-secrets.md) ·
  [0004 backup strategy](docs/adr/0004-backup-strategy.md) ·
  [0005 NAT instance + SSM instead of SSH](docs/adr/0005-nat-instance-and-ssm-instead-of-ssh.md) ·
  [0006 CI/CD with OIDC + SSM Run Command](docs/adr/0006-cicd-oidc-ssm.md)
- [Cost estimate and teardown](docs/cost.md) · [CHANGELOG](CHANGELOG.md)
