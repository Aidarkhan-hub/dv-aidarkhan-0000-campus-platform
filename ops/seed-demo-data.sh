#!/usr/bin/env bash
# Creates a few themed records through the public API (for screenshots/demo).
# Usage: seed-demo-data.sh BASE_URL [COUNT]
set -euo pipefail
[[ "${1:-}" == -h || "${1:-}" == --help || -z "${1:-}" ]] && { sed -n '2,3p' "$0"; exit 2; }
base="${1%/}" count="${2:-10}"
for i in $(seq 1 "$count"); do
  curl -fsS -X POST "$base/api/items" -H 'content-type: application/json' \
    -d "{\"title\":\"Demo record #$i\",\"description\":\"seeded $(date -u +%F)\"}" >/dev/null
done
curl -fsS "$base/api/items?limit=100" | python3 -c 'import json,sys; print(len(json.load(sys.stdin)), "items")'
