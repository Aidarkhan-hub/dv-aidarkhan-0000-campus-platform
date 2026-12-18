#!/usr/bin/env bash
# Database backup to S3 (PostgreSQL or MySQL).
#
# Usage:
#   backup.sh                       dump + upload in one go (needs pg_dump/mysqldump AND aws)
#   backup.sh --dump-only  DIR      only dump into DIR       (CronJob init container: postgres/mysql image)
#   backup.sh --upload-only DIR     only upload DIR's dump   (CronJob main container: aws-cli image)
#   backup.sh -h | --help
#
# Environment:
#   DB_ENGINE      postgresql | mysql                       (required)
#   DB_HOST, DB_PORT, DB_NAME, DB_USER                       (dump)
#   DB_PASSWORD or DB_PASSWORD_FILE                          (dump; never on the command line)
#   BACKUP_BUCKET  e.g. <prefix>-backups                     (upload)
#   AWS credentials: instance role only (IMDSv2) - no keys.
#
# Object key: s3://$BACKUP_BUCKET/$DB_ENGINE/$DB_NAME/YYYY/MM/DD/<name>-<UTC timestamp>.<ext>
# plus a pointer object  $DB_ENGINE/$DB_NAME/LATEST  used by restore.sh.
# Exit codes: 0 ok, 1 runtime failure, 2 usage/config error.
set -euo pipefail

usage() { sed -n '2,19p' "$0" | sed 's/^# \{0,1\}//'; exit "${1:-2}"; }
log() { printf '%s backup: %s\n' "$(date -u +%FT%TZ)" "$*" >&2; }
die() { log "ERROR: $*"; exit 1; }

mode=full dir=""
case "${1:-}" in
  -h|--help) usage 0 ;;
  --dump-only) mode=dump; dir="${2:-}" ;;
  --upload-only) mode=upload; dir="${2:-}" ;;
  "") ;;
  *) log "unknown argument: $1"; usage 2 ;;
esac
if [[ "$mode" != full && -z "$dir" ]]; then log "$1 needs a directory"; usage 2; fi

: "${DB_ENGINE:?DB_ENGINE is required (postgresql|mysql)}"
: "${DB_NAME:=campus}"
case "$DB_ENGINE" in postgresql) ext=dump ;; mysql) ext=sql.gz ;; *) log "bad DB_ENGINE=$DB_ENGINE"; exit 2 ;; esac

if [[ "$mode" == full ]]; then
  dir="$(mktemp -d)"
  trap 'rm -rf "$dir"' EXIT
fi
mkdir -p "$dir"

do_dump() {
  : "${DB_HOST:?}" "${DB_USER:?}"
  if [[ -n "${DB_PASSWORD_FILE:-}" ]]; then DB_PASSWORD="$(<"$DB_PASSWORD_FILE")"; fi
  : "${DB_PASSWORD:?DB_PASSWORD or DB_PASSWORD_FILE is required}"
  local ts file
  ts="$(date -u +%Y%m%dT%H%M%SZ)"
  file="$dir/${DB_NAME}-${ts}.${ext}"
  # A fresh pod can be refused for a few seconds until the NetworkPolicy
  # controller learns its IP: wait for the database instead of failing at once.
  local i
  for i in $(seq 1 24); do
    if [[ "$DB_ENGINE" == postgresql ]]; then
      pg_isready -q -h "$DB_HOST" -p "${DB_PORT:-5432}" && break
    else
      MYSQL_PWD="$DB_PASSWORD" mysqladmin ping -h "$DB_HOST" -P "${DB_PORT:-3306}" -u "$DB_USER" --silent && break
    fi
    log "database not reachable yet (attempt $i/24), retrying in 5 s"
    sleep 5
  done
  log "dumping $DB_ENGINE database $DB_NAME from $DB_HOST as $DB_USER"
  if [[ "$DB_ENGINE" == postgresql ]]; then
    PGPASSWORD="$DB_PASSWORD" pg_dump -h "$DB_HOST" -p "${DB_PORT:-5432}" -U "$DB_USER" \
      -d "$DB_NAME" --format=custom --compress=6 --no-password --file "$file" \
      || die "pg_dump failed"
  else
    MYSQL_PWD="$DB_PASSWORD" mysqldump -h "$DB_HOST" -P "${DB_PORT:-3306}" -u "$DB_USER" \
      --single-transaction --routines --triggers --no-tablespaces "$DB_NAME" | gzip -6 > "$file" \
      || die "mysqldump failed"
  fi
  [[ -s "$file" ]] || die "dump file is empty: $file"
  sha256sum "$file" | awk '{print $1}' > "$file.sha256"
  basename "$file" > "$dir/FILENAME"
  log "dump ok: $(basename "$file") ($(du -h "$file" | cut -f1))"
}

do_upload() {
  : "${BACKUP_BUCKET:?BACKUP_BUCKET is required}"
  [[ -f "$dir/FILENAME" ]] || die "no dump found in $dir (did the dump step run?)"
  local name day key sum
  name="$(<"$dir/FILENAME")"
  day="$(date -u +%Y/%m/%d)"
  key="$DB_ENGINE/$DB_NAME/$day/$name"
  sum="$(<"$dir/$name.sha256")"
  log "uploading to s3://$BACKUP_BUCKET/$key"
  aws s3 cp --only-show-errors "$dir/$name" "s3://$BACKUP_BUCKET/$key" --metadata "sha256=$sum" \
    || die "upload failed"
  printf '%s\n' "$key" | aws s3 cp --only-show-errors - "s3://$BACKUP_BUCKET/$DB_ENGINE/$DB_NAME/LATEST" \
    || die "could not update LATEST pointer"
  aws s3api head-object --bucket "$BACKUP_BUCKET" --key "$key" >/dev/null || die "uploaded object not found"
  log "backup ok: s3://$BACKUP_BUCKET/$key sha256=$sum"
}

case "$mode" in
  dump) do_dump ;;
  upload) do_upload ;;
  full) do_dump; do_upload ;;
esac
