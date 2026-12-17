#!/usr/bin/env bash
# Restore the database from a backup in S3. Run ON THE SERVER as root
# (aws ssm start-session --target <server_instance_id>; sudo -i).
#
# Usage: restore.sh [-y] [latest | S3_KEY]
#   latest   (default) the object named in <engine>/campus/LATEST
#   S3_KEY   e.g. postgresql/campus/2026/12/01/campus-20261201T021500Z.dump
#   -y       don't ask for confirmation
#
# What it does: download -> verify sha256 -> stop app writes (scale to 0) ->
# restore as admin (pg_restore --clean / mysql) -> scale back -> print row count.
# Exit codes: 0 ok, 1 failure, 2 usage error.
set -euo pipefail
# shellcheck source=ops/lib.sh
. "$(dirname "$0")/lib.sh"

usage() { sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//'; exit "${1:-2}"; }
yes=0
while getopts ":yh" opt; do
  case "$opt" in y) yes=1 ;; h) usage 0 ;; *) usage 2 ;; esac
done
shift $((OPTIND - 1))
target="${1:-latest}"
need aws kubectl sha256sum

engine="$(db_engine)"
bucket="${BACKUP_BUCKET:-$PREFIX-backups}"
if [[ "$target" == latest ]]; then
  key="$(aws s3 cp --only-show-errors "s3://$bucket/$engine/campus/LATEST" -)" || die "no LATEST pointer in s3://$bucket/$engine/campus/"
else
  key="$target"
fi
log "restoring $engine from s3://$bucket/$key"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
file="$tmp/$(basename "$key")"
aws s3 cp --only-show-errors "s3://$bucket/$key" "$file" || die "download failed"
want="$(aws s3api head-object --bucket "$bucket" --key "$key" --query 'Metadata.sha256' --output text)"
have="$(sha256sum "$file" | awk '{print $1}')"
[[ "$want" == "None" || "$want" == "$have" ]] || die "checksum mismatch: expected $want got $have"
log "checksum ok ($have)"

if (( ! yes )); then
  read -r -p "This REPLACES the data in $PREFIX-db-0 ($engine). Continue? [y/N] " ans
  [[ "$ans" == [yY]* ]] || die "aborted"
fi

replicas="$(kubectl -n "$NS" get deploy "$PREFIX-app" -o jsonpath='{.spec.replicas}')"
log "pausing app writes (HPA min stays; scaling deploy to 0, was $replicas)"
kubectl -n "$NS" patch hpa "$PREFIX-app" -p '{"spec":{"minReplicas":1,"maxReplicas":1}}' >/dev/null
kubectl -n "$NS" scale deploy "$PREFIX-app" --replicas=0 >/dev/null
restore_app() {
  kubectl -n "$NS" patch hpa "$PREFIX-app" -p '{"spec":{"minReplicas":2,"maxReplicas":6}}' >/dev/null || true
  kubectl -n "$NS" scale deploy "$PREFIX-app" --replicas="${replicas:-2}" >/dev/null || true
}
trap 'restore_app; rm -rf "$tmp"' EXIT

pod="$PREFIX-db-0"
if [[ "$engine" == postgresql ]]; then
  kubectl -n "$NS" exec -i "$pod" -c postgres -- bash -c \
    'PGPASSWORD="$ADMIN_PASSWORD" pg_restore -h 127.0.0.1 -U admin -d campus --clean --if-exists --no-owner --exit-on-error' \
    < "$file" || die "pg_restore failed"
  count_cmd='PGPASSWORD="$ADMIN_PASSWORD" psql -h 127.0.0.1 -U admin -d campus -tAc "select count(*) from items"'
  container=postgres
else
  gunzip -c "$file" | kubectl -n "$NS" exec -i "$pod" -c mysql -- bash -c \
    'MYSQL_PWD="$ADMIN_PASSWORD" mysql -h 127.0.0.1 -u admin campus' || die "mysql restore failed"
  count_cmd='MYSQL_PWD="$ADMIN_PASSWORD" mysql -h 127.0.0.1 -u admin -N -e "select count(*) from campus.items"'
  container=mysql
fi
restore_app
trap 'rm -rf "$tmp"' EXIT
kubectl -n "$NS" rollout status deploy "$PREFIX-app" --timeout=180s
rows="$(kubectl -n "$NS" exec "$pod" -c "$container" -- bash -c "$count_cmd")"
log "restore done: items table has $rows rows"
