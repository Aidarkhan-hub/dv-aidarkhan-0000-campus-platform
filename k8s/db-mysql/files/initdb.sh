#!/bin/bash
# initdb hook for mysql:8.4 - runs ONCE on an empty data directory.
# 1) server-side password policy (variant), 2) users, 3) schema as admin.
set -euo pipefail
: "${ADMIN_PASSWORD:?}" "${APP_RW_PASSWORD:?}" "${APP_RO_PASSWORD:?}" "${PASSWORD_MIN_LENGTH:?}" "${MYSQL_SPECIAL_COUNT:?}"
root=(mysql --protocol=socket -uroot -p"${MYSQL_ROOT_PASSWORD}")

"${root[@]}" <<SQL
INSTALL COMPONENT 'file://component_validate_password';
SET PERSIST validate_password.policy = 'MEDIUM';
SET PERSIST validate_password.length = ${PASSWORD_MIN_LENGTH};
SET PERSIST validate_password.mixed_case_count = 1;
SET PERSIST validate_password.number_count = 1;
SET PERSIST validate_password.special_char_count = ${MYSQL_SPECIAL_COUNT};
SQL

esc() { printf '%s' "$1" | sed "s/'/''/g"; }
sed -e "s/{{ADMIN_PASSWORD}}/$(esc "$ADMIN_PASSWORD" | sed 's/[&/\]/\\&/g')/" \
    -e "s/{{APP_RW_PASSWORD}}/$(esc "$APP_RW_PASSWORD" | sed 's/[&/\]/\\&/g')/" \
    -e "s/{{APP_RO_PASSWORD}}/$(esc "$APP_RO_PASSWORD" | sed 's/[&/\]/\\&/g')/" \
    /db-sql/roles.sql | "${root[@]}"
mysql --protocol=socket -uadmin -p"${ADMIN_PASSWORD}" < /db-sql/schema.sql
echo "validate_password, users admin/app_rw/app_ro and schema created"
