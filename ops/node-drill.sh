#!/usr/bin/env bash
# Node failure drill (k3s-2-nodes): drain the SERVER node, so the app pods are
# rescheduled onto the agent while the app keeps answering; then uncordon.
# (The DB is pinned to the private agent on purpose, so the drill drains the other node.)
# Run ON THE SERVER, with load-test.sh running from your laptop at the same time.
#
# Usage: node-drill.sh [NODE]       default NODE = <prefix>-server
# Exit codes: 0 ok, 1 failure.
set -euo pipefail
# shellcheck source=ops/lib.sh
. "$(dirname "$0")/lib.sh"
[[ "${1:-}" == -h || "${1:-}" == --help ]] && { sed -n '2,9p' "$0"; exit 0; }
node="${1:-$PREFIX-server}"

echo "== before"; kubectl -n "$NS" get pods -o wide -l app.kubernetes.io/name=campus-app
log "cordon + drain $node"
kubectl drain "$node" --ignore-daemonsets --delete-emptydir-data --timeout=300s
echo "== after drain"; kubectl -n "$NS" get pods -o wide -l app.kubernetes.io/name=campus-app
kubectl -n "$NS" rollout status deploy/"$PREFIX-app" --timeout=300s
"$(dirname "$0")/healthcheck.sh" "http://127.0.0.1" || die "app not answering during the drill"
read -r -t 120 -p "Drill done. Press Enter to uncordon $node (auto in 120 s) " _ || true
kubectl uncordon "$node"
kubectl get nodes -o wide
