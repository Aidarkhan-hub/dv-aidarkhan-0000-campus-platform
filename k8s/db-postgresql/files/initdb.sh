#!/bin/bash
# initdb hook: runs ONCE, when the data directory is empty (first start).
# Passwords come from the Kubernetes Secret (synced from AWS SSM), never from git.
set -euo pipefail
: "${ADMIN_PASSWORD:?}" "${APP_RW_PASSWORD:?}" "${APP_RO_PASSWORD:?}"
psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" \
  -v admin_pw="$ADMIN_PASSWORD" -v rw_pw="$APP_RW_PASSWORD" -v ro_pw="$APP_RO_PASSWORD" \
  -f /db-sql/roles.sql
psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" -f /db-sql/schema.sql
echo "roles admin/app_rw/app_ro and schema created"
