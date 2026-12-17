#!/usr/bin/env bash
# Health check of the running platform. Run from anywhere (HTTP checks) or on the
# server (adds Kubernetes checks).
#
# Usage: healthcheck.sh [-k] [-t SECONDS] BASE_URL
#   -k          also check Kubernetes objects (needs kubectl; run on the server)
#   -t SECONDS  HTTP timeout per request (default 5)
#   BASE_URL    e.g. http://203.0.113.10   (terraform output app_url)
#
# Exit codes: 0 healthy, 1 unhealthy, 2 usage error.
set -euo pipefail

usage() { sed -n '2,11p' "$0" | sed 's/^# \{0,1\}//'; exit "${1:-2}"; }
k8s=0 timeout=5
while getopts ":kt:h" opt; do
  case "$opt" in
    k) k8s=1 ;;
    t) timeout="$OPTARG" ;;
    h) usage 0 ;;
    *) usage 2 ;;
  esac
done
shift $((OPTIND - 1))
base="${1:-}"
[[ -n "$base" ]] || usage 2
base="${base%/}"

fail=0
check() { # name url expected-code
  local code
  code="$(curl -s -o /tmp/hc.$$ -w '%{http_code}' --max-time "$timeout" "$2" || echo 000)"
  if [[ "$code" == "$3" ]]; then
    printf 'OK    %-10s %s -> %s\n' "$1" "$2" "$code"
  else
    printf 'FAIL  %-10s %s -> %s %s\n' "$1" "$2" "$code" "$(head -c 200 /tmp/hc.$$ 2>/dev/null || true)"
    fail=1
  fi
  rm -f /tmp/hc.$$
}

check liveness "$base/healthz" 200
check readiness "$base/readyz" 200
check info "$base/info" 200
check api "$base/api/items?limit=1" 200

if (( k8s )); then
  # shellcheck source=ops/lib.sh
  . "$(dirname "$0")/lib.sh"
  ready="$(kubectl -n "$NS" get deploy "$PREFIX-app" -o jsonpath='{.status.readyReplicas}' 2>/dev/null || echo 0)"
  want="$(kubectl -n "$NS" get deploy "$PREFIX-app" -o jsonpath='{.spec.replicas}' 2>/dev/null || echo '?')"
  if [[ "${ready:-0}" -ge 1 ]]; then echo "OK    replicas   $ready/$want ready"; else echo "FAIL  replicas   ${ready:-0}/$want ready"; fail=1; fi
  if kubectl -n "$NS" get pod "$PREFIX-db-0" -o jsonpath='{.status.containerStatuses[0].ready}' 2>/dev/null | grep -q true; then
    echo "OK    database   $PREFIX-db-0 ready"
  else
    echo "FAIL  database   $PREFIX-db-0 not ready"; fail=1
  fi
  notready="$(kubectl get nodes --no-headers | awk '$2 != "Ready"' | wc -l)"
  if [[ "$notready" -eq 0 ]]; then echo "OK    nodes      all Ready"; else echo "FAIL  nodes      $notready not Ready"; fail=1; fi
fi

if (( fail )); then
  echo "UNHEALTHY - see README.md#troubleshooting" >&2
  exit 1
fi
echo "HEALTHY"
