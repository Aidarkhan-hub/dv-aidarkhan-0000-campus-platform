#!/usr/bin/env bash
# Generates load and counts failed requests. Used for:
#   - the HPA demo (CPU goes above the variant's hpa_cpu_target -> replicas grow)
#   - the zero-downtime rolling update proof (run it while deploying: 0 errors)
#
# Usage: load-test.sh [-c CONCURRENCY] [-d SECONDS] [-p PATH] BASE_URL
#   defaults: -c 20 -d 120 -p /api/items?limit=50
# Uses `hey` if installed (go install github.com/rakyll/hey@latest), else curl.
# Exit codes: 0 no failed requests, 1 some requests failed, 2 usage error.
set -euo pipefail
usage() { sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'; exit "${1:-2}"; }
c=20 d=120 path='/api/items?limit=50'
while getopts ":c:d:p:h" opt; do
  case "$opt" in c) c="$OPTARG" ;; d) d="$OPTARG" ;; p) path="$OPTARG" ;; h) usage 0 ;; *) usage 2 ;; esac
done
shift $((OPTIND - 1))
base="${1:-}"; [[ -n "$base" ]] || usage 2
url="${base%/}$path"

if command -v hey >/dev/null; then
  out="$(hey -z "${d}s" -c "$c" "$url")"
  echo "$out"
  bad="$(echo "$out" | awk '/Status code distribution/{f=1;next} f && /\[[0-9]+\]/{gsub(/[\[\]]/,"",$1); if ($1 !~ /^2/) s+=$2} END{print s+0}')"
  errs="$(echo "$out" | awk '/Error distribution/{f=1;next} f && /\[[0-9]+\]/{gsub(/[\[\]]/,"",$1); s+=$1} END{print s+0}')"
  bad=$((bad + errs))
else
  tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
  end=$(( $(date +%s) + d ))
  worker() { while (( $(date +%s) < end )); do curl -s -o /dev/null -w '%{http_code}\n' --max-time 10 "$url" || echo 000; done > "$tmp/$1"; }
  for i in $(seq 1 "$c"); do worker "$i" & done
  wait
  total="$(cat "$tmp"/* | wc -l)"
  bad="$(cat "$tmp"/* | grep -vc '^2' || true)"
  echo "requests: $total   non-2xx/failed: $bad"
  cat "$tmp"/* | sort | uniq -c | sort -rn
fi
if [[ "$bad" -gt 0 ]]; then echo "RESULT: $bad failed requests"; exit 1; fi
echo "RESULT: 0 failed requests"
