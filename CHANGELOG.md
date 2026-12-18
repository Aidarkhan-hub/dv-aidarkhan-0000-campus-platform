# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow
[Semantic Versioning](https://semver.org/). Each `vX.Y.Z` tag triggers `release.yml`,
which publishes the matching section below as a GitHub Release.

## [Unreleased]

## [1.1.0] - 2026-12-18
### Changed
- Applied the personal variant from the instructor: prefix dv-aidarkhan-doyanbay-1102,
  VPC 10.118.0.0/16, MySQL 8.4 + ClickHouse, k3s-1-node (+ private data agent),
  password policy 14 / no symbol, HPA 50 %, alerts 3 % / 500 ms, backups 41 1 * * * kept 7 days.
- Platform rebuilt from zero with Terraform for the new variant; data agent is c7i-flex.large.
### Fixed
- ClickHouse runs as non-root with a read-only root filesystem (IaC gate).
- App decodes the percent-encoded ClickHouse password from CLICKHOUSE_URL.
- ops/rotate-secret.sh --from-ssm: rotation works with a read-only node role.

## [1.0.0] - 2026-12-xx
### Added
- README with the architecture diagram, deploy-from-zero, rollback and troubleshooting.
- ADRs 0001–0006, cost estimate and teardown log, project report.

## [0.3.0] - 2026-12-xx
### Added
- Central logging: Grafana Loki (7-day retention) + Grafana Alloy for all pods.
- request_id tracing through LogQL (`| json | request_id="…"`), logs panel on the dashboard.
- Alternative Fluent Bit → CloudWatch Logs stack for the `cloud-logging-fluentbit` variant.

## [0.2.0] - 2026-12-xx
### Added
- kube-prometheus-stack (Prometheus, Alertmanager, Grafana, node-exporter, kube-state-metrics).
- ServiceMonitors for the app and the DB exporter.
- Grafana dashboard (RED, pods, HPA, nodes, DB, backups) exported as JSON.
- 8 alert rules, including 5xx error rate and p95 latency with the variant thresholds.
- Drills: `ops/alert-drill.sh`, `ops/load-test.sh`, `ops/node-drill.sh`.

## [0.1.0] - 2026-12-xx
### Added
- App: variant password policy (`PASSWORD_REQUIRE_SYMBOL`), `ITEM_NOUN`, `/api/chaos`.
- CI gates: gitleaks, Trivy image, pip-audit, trivy config, password-policy job; variant renderer.
- ops scripts: backup, restore, healthcheck, deploy, rollback, secret rotation.
- Terraform: VPC with the variant CIDR, public/private subnets, security groups, k3s server +
  private agent with cloud-init, IAM instance profile, ECR, S3 (+ lifecycle), SSM, GitHub OIDC.
- Kubernetes: Deployment (2+ replicas, probes, limits), Service, Ingress, HPA, PDB,
  secrets from SSM via External Secrets.
- Self-hosted PostgreSQL StatefulSet with admin/app_rw/app_ro roles, server-side password
  policy, NetworkPolicy, scheduled backups to S3.
- CD on merge to main, release on tags with production approval, rollback workflow.
