# 0006. CI/CD: GitHub OIDC role + deploy through SSM Run Command

- Status: accepted
- Date: 2026-12

## Decision

- **CI** (`ci.yml`, every PR): ruff, pytest, shellcheck, variant-sync, and the gates
  gitleaks (full history), pip-audit, Trivy image (HIGH/CRITICAL, fixed only),
  trivy config (Terraform + k8s + Dockerfile), terraform validate, kubeconform, and the
  password-policy job. Branch protection requires them.
- **Auth to AWS:** GitHub OIDC → IAM role `<prefix>-github-actions`. Its trust policy
  allows only `main`, `v*` tags and the `staging`/`production` environments. No
  access keys are stored in GitHub.
- **CD** (`cd.yml`, merge to main): build → push `ECR:<12-char SHA>` (immutable tags) →
  `scripts/ssm-run.sh "/opt/platform/ops/deploy.sh -r <sha> <tag>"` →
  record the tag in SSM → smoke test.
- **Release** (`release.yml`, tag `vX.Y.Z`): re-tag the tested SHA image with the semver
  tag (same digest, no rebuild) → deploy in the **production** environment (required
  reviewer = manual approval) → GitHub Release from CHANGELOG.md.
- **Rollback:** `rollback.yml` (one workflow run), or `ops/rollback.sh` on the server.
  `deploy.sh` also rolls back automatically if the new ReplicaSet doesn't become ready.

## Why SSM Run Command instead of a kubeconfig in CI

The Kubernetes API stays private, and there is no long-lived cluster credential in
GitHub. Every deploy is logged in SSM and CloudTrail.

## Consequences

Staging and production are the same cluster and namespace (one small cluster on the
budget). "Production" means an approved semver release. A second namespace or
cluster would be the next step.
