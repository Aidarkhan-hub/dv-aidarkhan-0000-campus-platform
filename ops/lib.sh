#!/usr/bin/env bash
# Shared helpers for ops/*.sh that run on the k3s server (via SSM Session Manager
# or SSM Run Command). Not executed directly.
# shellcheck disable=SC2034  # variables are used by the scripts that source this file
set -euo pipefail

if [[ -r /etc/platform.env ]]; then
  set -a
  # shellcheck disable=SC1091
  . /etc/platform.env
  set +a
fi
: "${PREFIX:?PREFIX not set (expected in /etc/platform.env)}"
NS="${NS:-$PREFIX}"
NS_MON="${NS_MON:-$PREFIX-monitoring}"
SSM_PATH="${SSM_PATH:-/$PREFIX}"
export KUBECONFIG="${KUBECONFIG:-/etc/rancher/k3s/k3s.yaml}"
export AWS_DEFAULT_REGION="${AWS_DEFAULT_REGION:-${AWS_REGION:-eu-central-1}}"
REPO_DIR="${REPO_DIR:-/opt/platform}"

log() { printf '%s %s: %s\n' "$(date -u +%FT%TZ)" "$(basename "$0")" "$*" >&2; }
die() { log "ERROR: $*"; exit 1; }
need() { for c in "$@"; do command -v "$c" >/dev/null || die "missing command: $c"; done; }

db_engine() {
  if kubectl -n "$NS" get statefulset "$PREFIX-db" -o jsonpath='{.spec.template.spec.containers[0].name}' 2>/dev/null | grep -q mysql; then
    echo mysql
  else
    echo postgresql
  fi
}

ssm_get() { aws ssm get-parameter --with-decryption --name "$1" --query Parameter.Value --output text; }

# Install/update the platform charts (k3s helm-controller watches the manifests
# dir) and wait for the CRDs the app layer needs. Run from $REPO_DIR. Idempotent.
sync_platform() {
  local f charts=() manifests=/var/lib/rancher/k3s/server/manifests
  for f in k8s/platform/*.yaml; do [[ -e "$f" ]] && charts+=("$f"); done
  log "syncing ${#charts[@]} platform charts"
  for f in "${charts[@]}"; do
    install -m 0600 "$f" "$manifests/$PREFIX-$(basename "$f")"
  done
  if [[ -f k8s/platform/10-external-secrets.yaml ]]; then
    wait_crd externalsecrets.external-secrets.io
    wait_crd clustersecretstores.external-secrets.io
    kubectl -n "$PREFIX-external-secrets" rollout status deploy/"$PREFIX"-eso-webhook --timeout=300s
  fi
  if [[ -f k8s/platform/20-kube-prometheus-stack.yaml ]]; then
    wait_crd servicemonitors.monitoring.coreos.com
    wait_crd prometheusrules.monitoring.coreos.com
  fi
}

wait_crd() {
  for _ in $(seq 1 120); do kubectl get crd "$1" >/dev/null 2>&1 && return 0; sleep 5; done
  die "CRD $1 did not appear"
}
