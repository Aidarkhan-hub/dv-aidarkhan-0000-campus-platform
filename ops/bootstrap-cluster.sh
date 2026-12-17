#!/usr/bin/env bash
# Installs the platform on a fresh k3s server and redeploys the last released app
# version. Called by bootstrap-node.sh; safe to re-run by hand.
#
# Usage: bootstrap-cluster.sh
# Order: platform charts (k3s helm-controller) -> wait for CRDs -> ECR secret ->
#        app layer (k8s/) with the tag stored in SSM <prefix>/deploy/current_tag.
set -euo pipefail
# shellcheck source=ops/lib.sh
. "$(dirname "$0")/lib.sh"
[[ "${1:-}" == -h || "${1:-}" == --help ]] && { sed -n '2,8p' "$0"; exit 0; }

cd "$REPO_DIR"
if git fetch --quiet origin; then
  git checkout --quiet --detach origin/main
else
  log "git fetch failed, using the checked-out revision"
fi

sync_platform

if [[ ! -f k8s/namespaces/namespaces.yaml ]]; then
  log "no Kubernetes manifests in the repo yet - cluster is up, nothing to deploy"
  exit 0
fi
kubectl apply -f k8s/namespaces/namespaces.yaml
"$REPO_DIR/ops/ecr-refresh.sh"

tag="$(ssm_get "$SSM_PATH/deploy/current_tag" 2>/dev/null || echo none)"
if [[ "$tag" == none || -z "$tag" ]]; then
  log "no release recorded yet: applying the platform layer; CI will deploy the app"
  kubectl apply -k k8s/ || true
else
  "$REPO_DIR/ops/deploy.sh" "$tag"
fi
log "bootstrap finished"
