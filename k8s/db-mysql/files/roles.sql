-- Least-privilege users for MySQL 8.4 (variant db_engine = mysql).
-- Rendered at init by initdb.sh with passwords from the Kubernetes Secret.
--   admin  : DDL on campus.* (owns migrations, backups)
--   app_rw : DML only on campus.*  -> cannot DROP/CREATE
--   app_ro : SELECT only (+ PROCESS/REPLICATION CLIENT for mysqld-exporter)
CREATE USER 'admin'@'%'  IDENTIFIED BY '{{ADMIN_PASSWORD}}';
CREATE USER 'app_rw'@'%' IDENTIFIED BY '{{APP_RW_PASSWORD}}' WITH MAX_USER_CONNECTIONS 50;
CREATE USER 'app_ro'@'%' IDENTIFIED BY '{{APP_RO_PASSWORD}}' WITH MAX_USER_CONNECTIONS 10;

GRANT ALL PRIVILEGES ON campus.* TO 'admin'@'%';
GRANT SELECT, INSERT, UPDATE, DELETE ON campus.* TO 'app_rw'@'%';
GRANT SELECT ON campus.* TO 'app_ro'@'%';
GRANT PROCESS, REPLICATION CLIENT ON *.* TO 'app_ro'@'%';
FLUSH PRIVILEGES;
