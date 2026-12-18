#!/usr/bin/env bash
# Rotate a secret end-to-end: new value in SSM -> External Secrets syncs it into
# the cluster -> (DB passwords) ALTER the role -> rolling restart -> health check.
# Run ON THE SERVER.
#
# Usage: rotate-secret.sh [--from-ssm] app_rw|app_ro|admin|secret_key|grafana
#   --from-ssm  the new value was already written to SSM by an admin (the node
#               instance role may only READ parameters - least privilege), e.g.:
#                 laptop: aws ssm put-parameter --overwrite --type SecureString \
#                           --name /<prefix>/db/app_rw_password --value "$(python3 scripts/gen_password.py)"
#                 server: ops/rotate-secret.sh --from-ssm app_rw
# Exit codes: 0 ok, 1 failure, 2 usage error.
set -euo pipefail
# shellcheck source=ops/lib.sh
. "$(dirname "$0")/lib.sh"

usage() { sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//'; exit "${1:-2}"; }
from_ssm=0
if [[ "${1:-}" == --from-ssm ]]; then from_ssm=1; shift; fi
what="${1:-}"
case "$what" in
  app_rw|app_ro|admin) param="$SSM_PATH/db/${what}_password" ;;
  secret_key) param="$SSM_PATH/app/secret_key" ;;
  grafana) param="$SSM_PATH/grafana/admin_password" ;;
  -h|--help) usage 0 ;;
  *) usage 2 ;;
esac
need aws kubectl python3

if (( from_ssm )); then
  log "1/5 reading the new value an admin wrote to SSM $param"
  new="$(aws ssm get-parameter --with-decryption --name "$param" --query Parameter.Value --output text)"
else
  min_len="$(kubectl -n "$NS" get cm "$PREFIX-app-config" -o jsonpath='{.data.PASSWORD_MIN_LENGTH}')"
  new="$(python3 "$REPO_DIR/scripts/gen_password.py" --min-length "${min_len:-16}")"
  log "1/5 writing a new value to SSM $param"
  aws ssm put-parameter --name "$param" --type SecureString --overwrite --value "$new" >/dev/null
fi

if [[ "$what" == app_* || "$what" == admin ]]; then
  engine="$(db_engine)"
  log "2/5 changing the $what password inside $engine"
  # the new value travels via stdin (never argv); generated passwords contain no quotes
  if [[ "$engine" == postgresql ]]; then
    script=$(cat <<'SH'
pw="$(cat)"
psql -v ON_ERROR_STOP=1 -U postgres -d campus -v role="$1" -v pw="$pw" <<'SQL'
ALTER ROLE :"role" PASSWORD :'pw';
SQL
SH
)
    printf '%s' "$new" | kubectl -n "$NS" exec -i "$PREFIX-db-0" -c postgres -- bash -c "$script" _ "$what"
  else
    script=$(cat <<'SH'
pw="$(cat)"
MYSQL_PWD="$MYSQL_ROOT_PASSWORD" mysql -uroot -e "ALTER USER '$1'@'%' IDENTIFIED BY '$pw'"
SH
)
    printf '%s' "$new" | kubectl -n "$NS" exec -i "$PREFIX-db-0" -c mysql -- bash -c "$script" _ "$what"
  fi
fi

log "3/5 forcing External Secrets to sync now"
for es in "$PREFIX-app-secrets" "$PREFIX-db-secrets"; do
  kubectl -n "$NS" annotate externalsecret "$es" force-sync="$(date +%s)" --overwrite >/dev/null
done
kubectl -n "$NS_MON" annotate externalsecret "$PREFIX-grafana-secrets" force-sync="$(date +%s)" --overwrite >/dev/null
sleep 15

log "4/5 rolling restart of the consumers"
case "$what" in
  app_rw|secret_key) kubectl -n "$NS" rollout restart deploy/"$PREFIX-app"
                     kubectl -n "$NS" rollout status deploy/"$PREFIX-app" --timeout=300s ;;
  app_ro|grafana)    kubectl -n "$NS_MON" rollout restart deploy/"$PREFIX-grafana"
                     kubectl -n "$NS_MON" rollout status deploy/"$PREFIX-grafana" --timeout=300s ;;
  admin) log "admin is used by the backup CronJob; next run picks it up" ;;
esac

log "5/5 health check"
"$REPO_DIR/ops/healthcheck.sh" -k "http://127.0.0.1" -t 5 || die "unhealthy after rotation"
log "rotation of $what done (SSM version: $(aws ssm get-parameter --name "$param" --query Parameter.Version --output text))"
