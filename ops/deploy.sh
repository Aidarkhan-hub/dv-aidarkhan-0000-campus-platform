#!/usr/bin/env bash
# Deploy an image tag to the cluster. Run ON THE SERVER; CI calls it through
# SSM Run Command (no Kubernetes API exposed to the internet, no kubeconfig in CI).
#
# Usage: deploy.sh [-r GIT_REF] IMAGE_TAG
#   IMAGE_TAG   git SHA (CD on main) or semver tag vX.Y.Z (release). Never "latest".
#   -r GIT_REF  manifests revision to apply (default: origin/main)
#
# Applies k8s/ with the image pinned to <ECR>:<IMAGE_TAG>, waits for the rolling
# update and rolls back automatically if it does not become ready.
# Exit codes: 0 deployed, 1 failed (and rolled back), 2 usage error.
set -euo pipefail
# shellcheck source=ops/lib.sh
. "$(dirname "$0")/lib.sh"

usage() { sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'; exit "${1:-2}"; }
ref=origin/main
while getopts ":r:h" opt; do
  case "$opt" in r) ref="$OPTARG" ;; h) usage 0 ;; *) usage 2 ;; esac
done
shift $((OPTIND - 1))
tag="${1:-}"
[[ -n "$tag" ]] || usage 2
[[ "$tag" != latest ]] || die "refusing to deploy 'latest' - use a git SHA or a semver tag"
[[ "$tag" =~ ^[A-Za-z0-9._-]{1,128}$ ]] || die "invalid tag: $tag"
need git kubectl aws

repo_url="$(ssm_get "$SSM_PATH/deploy/ecr_repository")"
cd "$REPO_DIR"
git fetch --quiet --tags origin
git checkout --quiet --detach "$ref"
# the checkout may have replaced this very script: restart once with the new version
if [[ -z "${DEPLOY_REEXEC:-}" ]]; then
  DEPLOY_REEXEC=1 exec "$REPO_DIR/ops/deploy.sh" -r "$ref" "$tag"
fi
log "manifests at $(git rev-parse --short HEAD), image $repo_url:$tag"

sync_platform   # charts added in later PRs reach the running cluster too
"$REPO_DIR/ops/ecr-refresh.sh"

# A throw-away overlay pins the image and the version shown on /info.
overlay="$REPO_DIR/.deploy"  # outside k8s/: a base may not contain its overlay
rm -rf "$overlay"; mkdir -p "$overlay"
trap 'rm -rf "$overlay"' EXIT
cat > "$overlay/kustomization.yaml" <<YAML
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
resources:
  - ../k8s
images:
  - name: ${PREFIX}-campus-app
    newName: ${repo_url}
    newTag: "${tag}"
patches:
  - target:
      kind: Deployment
      name: ${PREFIX}-app
    patch: |-
      - op: add
        path: /spec/template/spec/containers/0/env/-
        value: {name: APP_VERSION, value: "${tag}"}
      - op: add
        path: /metadata/annotations
        value: {kubernetes.io/change-cause: "deploy ${tag} (manifests $(git rev-parse --short HEAD))"}
YAML

kubectl apply -k "$overlay"
if ! kubectl -n "$NS" rollout status deploy/"$PREFIX-app" --timeout=300s; then
  log "rollout did not become ready - rolling back"
  kubectl -n "$NS" rollout undo deploy/"$PREFIX-app"
  kubectl -n "$NS" rollout status deploy/"$PREFIX-app" --timeout=300s || true
  exit 1
fi
kubectl -n "$NS" get deploy "$PREFIX-app" -o wide
log "deployed $tag"
