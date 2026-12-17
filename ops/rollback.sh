#!/usr/bin/env bash
# Roll the app back. Run ON THE SERVER (or via the "rollback" GitHub workflow).
#
# Usage: rollback.sh               undo the last rollout (kubectl rollout undo)
#        rollback.sh TAG           redeploy a previous image tag (e.g. v1.2.0)
#        rollback.sh --history     show rollout history
# Exit codes: 0 ok, 1 failure, 2 usage error.
set -euo pipefail
# shellcheck source=ops/lib.sh
. "$(dirname "$0")/lib.sh"

case "${1:-}" in
  -h|--help) sed -n '2,8p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
  --history) kubectl -n "$NS" rollout history deploy/"$PREFIX-app"; exit 0 ;;
  "")
    log "undoing the last rollout of $PREFIX-app"
    kubectl -n "$NS" rollout undo deploy/"$PREFIX-app"
    kubectl -n "$NS" rollout status deploy/"$PREFIX-app" --timeout=300s
    kubectl -n "$NS" get deploy "$PREFIX-app" -o jsonpath='{.spec.template.spec.containers[0].image}{"\n"}'
    ;;
  -*) die "unknown option $1" ;;
  *) exec "$(dirname "$0")/deploy.sh" "$1" ;;
esac
