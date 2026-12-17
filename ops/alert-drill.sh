#!/usr/bin/env bash
# Fires an alert on purpose (for the report/defence) using the app's /api/chaos
# endpoint (CHAOS_ENABLED=yes). Run from your laptop or the server.
#
# Usage: alert-drill.sh errors|latency BASE_URL [MINUTES]
#   errors   ~20% of requests return 503 -> AppHighErrorRate fires after ~2-3 min
#   latency  ~10% of requests take 2 s   -> AppHighLatencyP95 fires after ~5-6 min
# Watch: Grafana -> Alerting, or Prometheus /alerts (kubectl port-forward).
# Exit codes: 0 done, 2 usage error.
set -euo pipefail
usage() { sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'; exit "${1:-2}"; }
[[ "${1:-}" == -h || "${1:-}" == --help ]] && usage 0
kind="${1:-}" base="${2:-}" minutes="${3:-6}"
[[ "$kind" == errors || "$kind" == latency ]] && [[ -n "$base" ]] || usage 2
base="${base%/}"
end=$(( $(date +%s) + minutes * 60 ))
n=0
echo "drill '$kind' against $base for $minutes min (Ctrl-C to stop)"
while (( $(date +%s) < end )); do
  for _ in 1 2 3 4; do curl -s -o /dev/null --max-time 5 "$base/api/items?limit=1" & done
  if [[ "$kind" == errors ]]; then
    curl -s -o /dev/null --max-time 5 "$base/api/chaos?status=503" &
  else
    for _ in 1 2 3 4 5 6 7 8 9; do curl -s -o /dev/null --max-time 5 "$base/healthz" & done
    curl -s -o /dev/null --max-time 5 "$base/api/chaos?status=200&delay_ms=2000" &
  fi
  wait
  n=$((n + 1))
  (( n % 60 == 0 )) && echo "  $(date -u +%T) sent $((n * 5)) batches"
  sleep 0.2
done
echo "drill finished; the alert resolves a few minutes after traffic is normal"
