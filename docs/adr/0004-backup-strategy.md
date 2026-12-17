# 0004. Database backups: logical dumps to S3 with lifecycle expiry

- Status: accepted
- Date: 2026-12

## Decision

- A **CronJob** `<prefix>-db-backup` runs on the variant schedule (`backup_cron_utc`, UTC).
  It is a two-container job using **one script**, `ops/backup.sh`:
  - init container (`postgres:18`): `pg_dump --format=custom` as **admin** into an emptyDir;
  - main container (`amazon/aws-cli`): upload to `s3://<prefix>-backups/postgresql/campus/YYYY/MM/DD/…`
    with a sha256 in the object metadata, then update the `LATEST` pointer.
- AWS access comes from the node role. Admin's password comes from the External Secret.
- **Retention:** an S3 lifecycle rule expires objects after `backup_retention_days`.
  Versioning is on, and noncurrent versions are deleted after 1 day (Terraform `s3.tf`).
- **Restore:** `ops/restore.sh [latest|key]` downloads the dump, checks its sha256,
  scales the app to 0, runs `pg_restore --clean`, scales the app back and prints the row count.
  It is tested end to end in the report: delete rows → restore → rows are back.
- An alert, `DatabaseBackupMissing`, fires if there has been no successful run in 26 h.

## Alternatives

- EBS snapshots: crash-consistent only, and tied to the volume and AZ.
- WAL archiving / PITR (pgBackRest, wal-g): better RPO, but too much to operate for this project.

## Consequences

RPO = up to 24 h, RTO = minutes. That is good enough for this service.
