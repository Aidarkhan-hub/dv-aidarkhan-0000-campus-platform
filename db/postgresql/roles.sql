-- Least-privilege roles for PostgreSQL (variant db_engine = postgresql).
-- Run as the superuser with psql variables (never hard-code passwords):
--   psql -v ON_ERROR_STOP=1 -v admin_pw=... -v rw_pw=... -v ro_pw=... -f roles.sql
-- In the cluster this runs once from the initdb hook (k8s/db-postgresql).
--
--   admin  : owns the schema and tables -> DDL (CREATE/ALTER/DROP), migrations, backups
--   app_rw : the app. DML only (SELECT/INSERT/UPDATE/DELETE). Cannot CREATE or DROP.
--   app_ro : reporting / Grafana / postgres-exporter. SELECT only (+ pg_monitor stats).

SET password_encryption = 'scram-sha-256';

CREATE ROLE admin  LOGIN PASSWORD :'admin_pw' CREATEROLE;
CREATE ROLE app_rw LOGIN PASSWORD :'rw_pw'    CONNECTION LIMIT 50;
CREATE ROLE app_ro LOGIN PASSWORD :'ro_pw'    CONNECTION LIMIT 10;

REVOKE ALL ON DATABASE campus FROM PUBLIC;
GRANT CONNECT, TEMPORARY ON DATABASE campus TO admin;
GRANT CONNECT ON DATABASE campus TO app_rw, app_ro;

-- Only admin may create objects; tables are owned by admin, so app_rw can't DROP them.
REVOKE CREATE ON SCHEMA public FROM PUBLIC;
ALTER SCHEMA public OWNER TO admin;
GRANT USAGE ON SCHEMA public TO app_rw, app_ro;

-- read-only server statistics for postgres-exporter and the Grafana DB panel
GRANT pg_monitor TO app_ro;

-- Every table admin creates later gets the same grants automatically.
ALTER DEFAULT PRIVILEGES FOR ROLE admin IN SCHEMA public GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO app_rw;
ALTER DEFAULT PRIVILEGES FOR ROLE admin IN SCHEMA public GRANT USAGE, SELECT ON SEQUENCES TO app_rw;
ALTER DEFAULT PRIVILEGES FOR ROLE admin IN SCHEMA public GRANT SELECT ON TABLES TO app_ro;
