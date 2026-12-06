# Knowledge

Labels: **Verified** (observed or tested, with evidence) · **Inferred**
(reasoned, not tested) · **Hypothesis** (to be tested)

Line numbers refer to `ozo-mariadb-backup.sh` version 1.0.2 as read on 2026-12-04.

## Environment and commands

- **No automated test suite exists**, so there is no test command yet. This is
  critical under the global testing standard; see M4 in [PLAN.md](PLAN.md).
  **Verified**: repo file listing 2026-12-04.
- Target platform: AlmaLinux, RHEL and Rocky Linux 9 and 10 from the One Zero
  One repository; Debian "PENDING". **Verified**: README.
- Build: `bash ozo-rpmbuild.sh` on an EL build host with `/srv/rpmbuild`,
  `rpmlint`, `rpmbuild` and a signing key. No shebang; `OSRELE=10` hard-coded.
  **Verified**. An el9 1.0.2 SRPM exists in `ozo-rpmbuild/SRPMS`, so the
  variable is presumably edited by hand for EL9 builds. **Inferred**.
- The spec is duplicated identically in `~/Git/Orchestrator/ozo-rpmbuild/SPECS/`.
  **Verified**: `diff` on 2026-12-04.
- Workstation tooling: `shellcheck`, `bats`, `rpmlint`, `rpmbuild`, Docker are
  not on the Git Bash PATH; WSL Debian 13 (trixie) has none of them.
  **Verified**: `command -v` checks on 2026-12-04.

## Architecture and key facts

- Runs as root from `/etc/cron.d/ozo-mariadb-backup` daily at 04:00 on the
  database server itself. **Verified**: cron file.
- Reads `/etc/ozo-mariadb-backup.conf` by `source` (Bash, as root).
  **Verified**: lines 57–60, 189.
- Lists databases with `mysql -Bse 'show databases'`, skips any whose name is
  found in `MARIADB_DUMP_SKIP_DB`, and for each runs `mysqldump ...
  --single-transaction --skip-lock-tables --routines=TRUE --flush-logs
  --default-character-set=utf8 --ignore-table=mysql.event` to
  `MARIADB_DUMP_DIR/YYYYmmdd-HHMMSS-<db>-mysqldump.sql`, then `bzip2`.
  **Verified**: lines 106–130.
- Retention: after a successful dump of a database, deletes that database's
  dumps with `-mtime +MARIADB_DUMP_KEEP_DAYS`. A failed dump never triggers
  deletion, which is the right way round. **Verified**: line 130.
- Logging: `logger -p local0.<level> -t "OZO MariaDB Backup"`. **Verified**: line 27.
- RPM: `/etc/ozo-mariadb-backup.conf` installed 0644 and **not**
  `%config(noreplace)`; cron file is `%config(noreplace)`; `Requires: bash`
  only; `%changelog` tops out at 1.0.1-1 while `Version: 1.0.2`; `License: GPL`
  while LICENSE is GPL v2. **Verified**: spec.

## Pitfalls and fixes

Found by reading; none reproduced yet. Each is confirmed or rejected in M2.

- The database password is world-readable: the config holding
  `MARIADB_DUMP_PASS` is installed 0644. **Verified** (spec line 31).
- The password is passed as `-p${MARIADB_DUMP_PASS}` on the `mysql` and
  `mysqldump` command lines (lines 106, 122), where any local user can read it
  from `ps` or `/proc/<pid>/cmdline` while they run. Use an option file
  (`--defaults-extra-file`, mode 0600) or Unix-socket authentication.
  **Verified** (code).
- Because the config isn't `%config(noreplace)`, an RPM upgrade replaces it
  with the shipped placeholder password; dumps then fail every night.
  **Inferred** from RPM's handling of non-`%config` files; test in M4.
- Dumps and the dump directory are created with root's default umask, so
  `/var/lib/mysql-dump` and every dump are probably world-readable.
  **Inferred**: no `umask` or `chmod` in the script; check modes in M4.
- A failed `mysqldump` logs an error but doesn't set `RETURN=1` (lines
  138–141), so a run where every dump fails can still exit 0; the partial
  `.sql` file is left behind uncompressed. **Verified** (code).
- `--default-character-set=utf8` is the 3-byte `utf8mb3`; 4-byte characters
  (emoji and some CJK) in `utf8mb4` data are probably damaged in the dump. Use
  `utf8mb4`. **Inferred**; test with a 4-byte character in M4.
- The skip check is a substring match (`grep -q "${DATABASE}"`, line 114), so a
  database named `info` or `schema` would be skipped silently. **Verified** (code).
- Errors are hidden: the program loop's output goes to `/dev/null` (line 193),
  and the final failure message is logged at `info` (line 199). **Verified**.
- `MARIADB_DUMP_KEEP_DAYS` isn't validated (line 62); the README calls it a
  "number of database backups" but it is an age in days. **Verified**.
- The service check is `systemctl is-active mariadb` (line 84), which would
  fail on MySQL (`mysqld`) despite the README's "should work with MySQL".
  **Inferred**.

## Developed expertise

- `--single-transaction` gives a consistent dump only for InnoDB tables;
  MyISAM or Aria tables can be caught mid-change. **Inferred** from MariaDB
  behaviour; worth one line in the README.
- `--flush-logs` once per database rotates the binary log once per database
  each night. **Inferred**; decide in M2 whether it's wanted.
- The dumps are local to the database server, so they're only a backup once
  another tool copies them off-host (for example OZO Rdiff Backup pulling
  `/var`). **Inferred** from design; the README should say so.

## Hypotheses to test

- The README's `GRANT SELECT, RELOAD, LOCK TABLES, SHOW VIEW` is enough for
  `--routines` and triggers on current MariaDB on EL9 and EL10. **Hypothesis**:
  test in the throwaway MariaDB; newer releases may need `SHOW CREATE ROUTINE`
  or `TRIGGER`.

## How `ozo-rpmbuild.sh` is used (the human, 2026-12-06)

- `ozo-rpmbuild.sh` is meant to be run on **each** RPMBuild VM (`OZO AlmaLinux 9
  RPMBuild` and `OZO AlmaLinux 10 RPMBuild`) to produce the RPM for that OS
  version. The packages are all `noarch`, so the OS version barely matters;
  building on each OS establishes the practice of building an RPM on a
  representative OS (the human, 2026-12-06).
- The human thinks they **download and extract the release `.tar.gz` from
  GitHub by hand** on the build host, then run the script from the extracted
  tree. **Unverified**: to check together with the human.
  The script itself only copies files from the current directory; it doesn't
  download anything.
- Consequences for changes to the script: it must work from an extracted
  release tarball, **with no `.git` directory** (so not `git archive`), and on
  both EL9 and EL10 (so `OSRELE`, hard-coded to 10 today, must be **determined at
  runtime**, for example from `rpm -E %{rhel}`; the human, 2026-12-06). Keep the human's steps working; if a change
  would alter them, raise it with the human first.
