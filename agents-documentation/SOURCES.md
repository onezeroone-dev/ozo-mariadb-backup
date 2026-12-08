# Sources

| Source | Accessed | What it established | Status |
|---|---|---|---|
| [../README.md](../README.md) | 2026-12-04 | Purpose, prerequisite `GRANT` for a `mysql-backup` user, install on EL9/EL10, variables, cron. No restore procedure. | Current |
| [../ozo-mariadb-backup.sh](../ozo-mariadb-backup.sh) | 2026-12-04 | Version 1.0.2 behaviour: validation, per-database dump, bzip2, retention by `find -mtime`, logging. Source of the findings in KNOWLEDGE.md. | Current |
| [../ozo-mariadb-backup.spec](../ozo-mariadb-backup.spec) | 2026-12-04 | Config installed 0644 and not `%config`; `Requires: bash` only; changelog stops at 1.0.1-1 while `Version` is 1.0.2. | Current |
| [../ozo-mariadb-backup](../ozo-mariadb-backup) | 2026-12-04 | Cron runs the script as root daily at 04:00. | Current |
| [../ozo-mariadb-backup.conf](../ozo-mariadb-backup.conf) | 2026-12-04 | Settings including `MARIADB_DUMP_PASS`; default retention 3 days. | Current |
| [../ozo-rpmbuild.sh](../ozo-rpmbuild.sh) | 2026-12-04 | Same build flow as OZO Rdiff Backup (only names and version differ). | Current |
| [../CHANGELOG.md](../CHANGELOG.md), [../LICENSE](../LICENSE) | 2026-12-04 | Releases 1.0.0 (2023-03-17), 1.0.1 (2025-08-03), 1.0.2 (2026-08-01, "Minor bugfix"); licence GPL version 2. | Current |
| `~/Git/Orchestrator/ozo-rpmbuild/SPECS/ozo-mariadb-backup.spec` and `SRPMS/` | 2026-12-04 | Spec identical to this repo's; SRPMs for 1.0.0–1.0.2 on el10 and 1.0.2 on el9. | Current |
| [MariaDB: mariadb-dump](https://mariadb.com/kb/en/mariadb-dump/) and [option files](https://mariadb.com/kb/en/configuring-mariadb-with-option-files/) | not yet read | To confirm required privileges, `--defaults-extra-file`, `utf8mb4`, and `--flush-logs` behaviour. | To consult |
| [MariaDB: unix_socket authentication](https://mariadb.com/kb/en/authentication-plugin-unix-socket/) | not yet read | For a password-free root option. | To consult |
