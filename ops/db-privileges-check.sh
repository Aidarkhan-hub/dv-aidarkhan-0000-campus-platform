#!/usr/bin/env bash
# Proves least privilege in the database. Run ON THE SERVER.
#   app_ro INSERT       -> must FAIL
#   app_rw DROP TABLE   -> must FAIL
#   app_rw INSERT/DELETE-> must WORK
#   weak password       -> must be REJECTED by the server-side policy
#
# Usage: db-privileges-check.sh
# Exit codes: 0 all expectations met, 1 a privilege is too wide / policy missing.
set -euo pipefail
# shellcheck source=ops/lib.sh
. "$(dirname "$0")/lib.sh"
[[ "${1:-}" == -h || "${1:-}" == --help ]] && { sed -n '2,10p' "$0"; exit 0; }

engine="$(db_engine)"
pod="$PREFIX-db-0"
fail=0
run() { # role sql
  local role="$1" sql="$2" var
  var="$(echo "${role}_PASSWORD" | tr '[:lower:]' '[:upper:]')"
  if [[ "$engine" == postgresql ]]; then
    kubectl -n "$NS" exec "$pod" -c postgres -- bash -c \
      "PGPASSWORD=\"\$$var\" psql -h 127.0.0.1 -U $role -d campus -v ON_ERROR_STOP=1 -tAc \"$sql\"" 2>&1
  else
    kubectl -n "$NS" exec "$pod" -c mysql -- bash -c \
      "MYSQL_PWD=\"\$$var\" mysql -h 127.0.0.1 -u $role campus -N -e \"$sql\"" 2>&1
  fi
}
expect() { # ok|fail description role sql
  local want="$1" desc="$2" out rc=0
  out="$(run "$3" "$4")" || rc=$?
  if [[ "$want" == fail && $rc -ne 0 ]] || [[ "$want" == ok && $rc -eq 0 ]]; then
    printf 'PASS  %-45s -> %s\n' "$desc" "$(echo "$out" | tail -1)"
  else
    printf 'FAIL  %-45s -> %s\n' "$desc" "$(echo "$out" | tail -1)"; fail=1
  fi
}

echo "== $engine least-privilege check =="
expect fail "app_ro cannot INSERT"            app_ro "INSERT INTO items (title, description, created_at) VALUES ('x','', now())"
expect fail "app_rw cannot DROP TABLE"        app_rw "DROP TABLE items"
expect fail "app_rw cannot CREATE TABLE"      app_rw "CREATE TABLE hack (id int)"
expect ok   "app_ro can SELECT"               app_ro "SELECT count(*) FROM items"
expect ok   "app_rw can INSERT + DELETE"      app_rw "INSERT INTO items (title, description, created_at) VALUES ('priv-check','', now()); DELETE FROM items WHERE title='priv-check'"

echo "== server-side password policy =="
if [[ "$engine" == postgresql ]]; then
  out="$(kubectl -n "$NS" exec "$pod" -c postgres -- psql -U postgres -d campus -c "CREATE ROLE weak_demo LOGIN PASSWORD 'Short1!'" 2>&1 || true)"
else
  out="$(kubectl -n "$NS" exec "$pod" -c mysql -- bash -c "MYSQL_PWD=\"\$MYSQL_ROOT_PASSWORD\" mysql -uroot -e \"CREATE USER 'weak_demo'@'%' IDENTIFIED BY 'Short1!'\"" 2>&1 || true)"
fi
if echo "$out" | grep -qiE 'too short|does not satisfy|ERROR'; then
  echo "PASS  weak password rejected                      -> $(echo "$out" | tail -1)"
else
  echo "FAIL  weak password was accepted: $out"; fail=1
fi
exit "$fail"
