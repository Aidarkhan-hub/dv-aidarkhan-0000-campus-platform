#!/usr/bin/env bash
# Creates/refreshes the image pull secret <prefix>-ecr-pull from the node's
# instance role (ECR tokens expire after 12 h; a systemd timer runs this every 6 h).
#
# Usage: ecr-refresh.sh
set -euo pipefail
# shellcheck source=ops/lib.sh
. "$(dirname "$0")/lib.sh"
[[ "${1:-}" == -h || "${1:-}" == --help ]] && { sed -n '2,6p' "$0"; exit 0; }
need aws kubectl jq

repo_url="$(ssm_get "$SSM_PATH/deploy/ecr_repository")" || die "cannot read $SSM_PATH/deploy/ecr_repository"
registry="${repo_url%%/*}"
kubectl get ns "$NS" >/dev/null 2>&1 || kubectl create ns "$NS"
# build the docker config in a pipe: the token never appears on a command line
aws ecr get-login-password \
  | jq -Rn --arg reg "$registry" 'input as $pw | {auths: {($reg): {auth: ("AWS:" + $pw | @base64)}}}' \
  | kubectl -n "$NS" create secret generic "$PREFIX-ecr-pull" --type=kubernetes.io/dockerconfigjson \
      --from-file=.dockerconfigjson=/dev/stdin --dry-run=client -o yaml \
  | kubectl apply -f - >/dev/null
log "pull secret $NS/$PREFIX-ecr-pull refreshed for $registry"
