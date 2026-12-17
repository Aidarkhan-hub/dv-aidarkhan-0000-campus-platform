-- Application schema, created by ADMIN (the app's create_all() then finds the
-- table and issues no DDL, because app_rw has no CREATE privilege).
-- Mirrors app/db.py (class Item). Idempotent: safe to re-run as a migration.
SET ROLE admin;

CREATE TABLE IF NOT EXISTS items (
    id              SERIAL PRIMARY KEY,
    title           VARCHAR(200) NOT NULL,
    description     TEXT         NOT NULL DEFAULT '',
    created_at      TIMESTAMP    NOT NULL DEFAULT (now() AT TIME ZONE 'utc'),
    attachment_key  VARCHAR(300),
    attachment_name VARCHAR(200),
    attachment_type VARCHAR(100)
);

GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO app_rw;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO app_rw;
GRANT SELECT ON ALL TABLES IN SCHEMA public TO app_ro;

RESET ROLE;
