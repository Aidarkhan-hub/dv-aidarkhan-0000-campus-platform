#!/usr/bin/env bash
# Fills the SSM SecureString placeholders created by Terraform with random values
# that satisfy the variant's password policy. Values are never printed or saved.
# Run once after `terraform apply`, from your laptop (aws cli with your admin profile).
#
# Usage: scripts/seed-secrets.sh [--force]
#   --force   overwrite values that are already set (= rotate everything; DB roles
#             are NOT changed - use ops/rotate-secret.sh for a live database)
# Exit codes: 0 ok, 1 failure, 2 usage error.
set -euo pipefail
cd "$(dirname "$0")/.."
usage() { sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'; exit "${1:-2}"; }
force=0
case "${1:-}" in --force) force=1 ;; -h|--help) usage 0 ;; "") ;; *) usage 2 ;; esac

set -a
# shellcheck disable=SC1091
. ./variant.env
set +a
command -v aws >/dev/null || { echo "aws cli is required" >&2; exit 1; }
export AWS_DEFAULT_REGION="$AWS_REGION"
path="/$RESOURCE_PREFIX"

names=(db/admin_password db/app_rw_password db/app_ro_password app/secret_key grafana/admin_password)
if [[ "$DB_ENGINE" == postgresql ]]; then names+=(db/postgres_password); else names+=(db/root_password); fi
[[ "$CLICKHOUSE_REQUIRED" == yes ]] && names+=(clickhouse/password)

for n in "${names[@]}"; do
  current="$(aws ssm get-parameter --with-decryption --name "$path/$n" --query Parameter.Value --output text 2>/dev/null || echo MISSING)"
  if [[ "$current" == MISSING ]]; then echo "missing $path/$n - run terraform apply first" >&2; exit 1; fi
  if [[ "$current" != PLACEHOLDER* && $force -eq 0 ]]; then echo "keep   $path/$n (already set)"; continue; fi
  if [[ "$n" == app/secret_key ]]; then
    value="$(python3 -c 'import secrets; print(secrets.token_urlsafe(48))')"
  else
    value="$(python3 scripts/gen_password.py --min-length "$PASSWORD_MIN_LENGTH" --length 24)"
  fi
  aws ssm put-parameter --name "$path/$n" --type SecureString --overwrite --value "$value" >/dev/null
  echo "set    $path/$n"
done
echo "done - values live only in SSM Parameter Store"
