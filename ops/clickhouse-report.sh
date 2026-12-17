#!/usr/bin/env bash
# Reads the analytics events the app writes to ClickHouse (clickhouse_required=yes).
# Usage: clickhouse-report.sh          Run ON THE SERVER.
set -euo pipefail
# shellcheck source=ops/lib.sh
. "$(dirname "$0")/lib.sh"
[[ "${1:-}" == -h || "${1:-}" == --help ]] && { sed -n '2,3p' "$0"; exit 0; }
kubectl -n "$NS" exec "$PREFIX-clickhouse-0" -- bash -c \
  'clickhouse-client --user analytics --password "$CLICKHOUSE_PASSWORD" -d campus --query "
     SELECT toStartOfHour(ts) AS hour, action, count() AS events
     FROM events GROUP BY hour, action ORDER BY hour DESC, action LIMIT 48 FORMAT PrettyCompact"'
