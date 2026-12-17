#!/usr/bin/env bash
# CI gate: calls POST /api/admin/check-password with WEAK and STRONG examples built
# from the variant (ci/password-policy.env) and fails if a weak one passes or a
# strong one is rejected.
#
# Usage: scripts/check-password-policy.sh BASE_URL
# Exit codes: 0 policy enforced, 1 policy broken, 2 usage error.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ -n "${1:-}" && "${1:-}" != -h ]] || { sed -n '2,8p' "$0" | sed 's/^# \{0,1\}//'; exit 2; }
base="${1%/}"
# shellcheck disable=SC1091
. ci/password-policy.env
n="$PASSWORD_MIN_LENGTH"
pad() { python3 -c "import sys; s=sys.argv[1]; print((s * 10)[: int(sys.argv[2])])" "$1" "$2"; }

weak=(
  "$(pad 'Ab1!' $((n - 1)))"      # one character too short
  "$(pad 'abcd1!' "$n")"          # no upper case
  "$(pad 'ABCD1!' "$n")"          # no lower case
  "$(pad 'Abcd!' "$n")"           # no digit
  "password123"                   # common
)
strong=("$(pad 'Xy7#Campus' $((n + 2)))" "Tr0ub4dor&3-horse-staple")
if [[ "$PASSWORD_REQUIRE_SYMBOL" == yes ]]; then
  weak+=("$(pad 'Abcd1234' "$n")")   # no symbol -> must fail in this variant
else
  strong+=("$(pad 'Abcd1234' "$n")") # no symbol -> must pass in this variant
fi

fail=0
call() { curl -fsS -X POST "$base/api/admin/check-password" -H 'content-type: application/json' \
  -d "$(python3 -c 'import json,sys; print(json.dumps({"password": sys.argv[1]}))' "$1")" \
  | python3 -c 'import json,sys; print(json.load(sys.stdin)["ok"])'; }
for p in "${weak[@]}"; do
  r="$(call "$p")"
  if [[ "$r" == False ]]; then echo "ok    weak   rejected (len ${#p})"; else echo "FAIL  weak password accepted (len ${#p})"; fail=1; fi
done
for p in "${strong[@]}"; do
  r="$(call "$p")"
  if [[ "$r" == True ]]; then echo "ok    strong accepted (len ${#p})"; else echo "FAIL  strong password rejected (len ${#p})"; fail=1; fi
done
echo "policy: min_length=$n require_symbol=$PASSWORD_REQUIRE_SYMBOL"
exit "$fail"
