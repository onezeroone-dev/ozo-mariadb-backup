# Knowledge

Labels: **Verified** (observed or tested, with evidence) · **Inferred**
(reasoned, not tested) · **Hypothesis** (to be tested)

Line numbers refer to `ozo-mariadb-backup.sh` 1.1.0 unless "1.0.2:" says
otherwise. The 1.0.2 findings and their status are in
[REVIEW-2026-12-06-CODE.md](REVIEW-2026-12-06-CODE.md).

## Environment and commands

- Shared Linux pitfalls (journald tags with spaces, libvirt after install, SSH `restrict` and host keys): `~/Git/Orchestrator/claude/knowledge/linux-pitfalls.md`.

- **Unit tests** (no database; stubs on a private PATH):
  `bats tests/unit` (72 tests: 58 behaviour tests with stubs, 4 static
  checks including `shellcheck` and a version-agreement check, and 10
  `ozo-rpmbuild.sh` tests in `rpmbuild.bats`). Needs bats with bats-support
  and bats-assert (`bats_load_library`, found in `/usr/lib/bats` on both lab
  VMs), ShellCheck, **`bzip2`**, GNU `stat` and `touch -d` (without `bzip2`,
  31 of 60 failed in Contesta's clean container). A missing ShellCheck fails
  the lint test (it used to skip). **Verified**: 72/72 on `ozo-lab-alma10`
  and `ozo-lab-debian13`, 2026-12-06; in a clean `debian:13` container as
  non-root, 72 pass with 1 skip (MB-7 owner test needs root), and without
  ShellCheck the lint test fails.
- **Integration and restore tests** (root, real MariaDB, run only when asked):
  `OZO_MARIADB_BACKUP_INTEGRATION=1 bats tests/integration`. Refuses to run
  unless the host name starts with `ozo-lab-` or
  `/etc/ozo-mariadb-backup-test-host` exists. Creates and drops `ozo_it_*`,
  `info`, `ozo-it-hyphen`, `x-ozo-it-hyphen` and the accounts
  `ozo_it_backup`, `ozo_it_oldgrant`; moves `/root/.my.cnf` aside during
  test 14 and puts it back; mounts a 64 KiB tmpfs in test 16. With the
  variable set but not root, `setup_file` fails (exit 1) instead of skipping;
  without the variable, or on a host that isn't a test host, it skips. 18
  tests: tests 5 and 6 restore into their own scratch databases
  (`ozo_it_t5`, `ozo_it_t6`), so they are order-independent; test 13 samples
  `/proc` and is supplementary; 13b records every client call's arguments
  through PATH wrappers and is the deterministic real-server check; 17 is
  the cross-version restore and skips unless `OZO_IT_FOREIGN_DUMPS` is set.
  **Verified**: 17 pass + 1 skip (17) on Alma (10.11.19) and Debian
  (11.8.9), 2026-12-06; databases and accounts gone afterwards. Shown
  2026-12-06: with the dump charset changed to `utf8` (utf8mb3), test 5 run
  alone fails; with `--triggers` and `--events` removed, test 6 run alone
  fails; 13b fails on 1.0.2 (password in `mysqldump`'s arguments).
- **Cross-version restore** (DeBrA's design, test 17): from the
  workstation, after syncing the repo to both VMs,
  `sh tests/integration/cross-version.sh ozo-lab-alma10 ozo-lab-debian13`.
  It runs test 1 on the source with `OZO_IT_EXPORT_DUMPS` (keeps the dumps
  and the fixture's fingerprints), copies them through the workstation, and
  runs test 17 on the target with `OZO_IT_FOREIGN_DUMPS`. **Verified**
  2026-12-06: 10.11.19 → 11.8.9 and 11.8.9 → 10.11.19 both pass.
  The reference is the **source's** fingerprint: a routine keeps the
  `collation_connection` it was created with (the server's utf8mb4 default:
  `utf8mb4_general_ci` on 10.11, `utf8mb4_uca1400_ai_ci` on 11.8), so a
  restored routine differs from the same fixture loaded natively on the
  other version. Tables, data, triggers, views and events matched either
  way. **Verified** (first run compared with the target's own fixture and
  failed on exactly those two routine lines).
- **Package test** (EL VM, root): `bash tests/package/rpm-lifecycle.sh
  OLD.rpm NEW.rpm`. Installs, upgrades and removes; leaves the package
  removed. **Verified**: 19/19 on Alma 10, 1.0.2 → 1.1.0 (2026-12-06,
  OLD.rpm built with `build-old-rpm.sh`).
- **Getting OLD.rpm:** `bash tests/package/build-old-rpm.sh REF|ARCHIVE
  OUTDIR` builds an older release unsigned from its own commit and spec, in
  a private scratch `_topdir`. In a clone, pass the tag or commit (`v1.0.2`;
  Contesta used `652a241`, whose shipped files are identical); the lab copy
  has no `.git`, so on the workstation run
  `git -c core.autocrlf=false archive --format=tar.gz --prefix=old/ -o
  old.tar.gz v1.0.2`, `scp` it to the VM and pass the file. **Verified**
  2026-12-06 on Alma: archive and ref modes give byte-identical 1.0.2 RPMs;
  a bad source exits 1.
- **Pitfall: `git archive` on Windows applies `core.autocrlf`.** The
  workstation has `core.autocrlf=true`; `v1.0.2` has no `.gitattributes`, so
  its archive came out with CRLF files (`Name: ...\r`, which broke the
  Source0 name; a CRLF script in the RPM would be broken too). 652a241 has
  `.gitattributes` (LF) and was fine. Always `git -c core.autocrlf=false
  archive`; `build-old-rpm.sh` does so itself and refuses a CRLF archive.
  **Verified** 2026-12-06.
- From the workstation: `sh ~/Git/Orchestrator/claude/labs/ozo-lab-sync.sh
  ~/Git/Orchestrator/ozo-mariadb-backup ozo-lab-alma10`, then
  `ssh ozo-lab-alma10 'cd /root/work/ozo-mariadb-backup && bats tests/unit'`.
- **Test builds of the RPM** (the `ozo-rpmbuild.sh` switches are the same in
  ozo-znap-and-zhip, ozo-rdiff-backup, ozo-mariadb-backup and
  ozo-virt-install since 2026-12-06):
  `OZO_RPMBUILD_TOPDIR=<scratch dir> OZO_RPMBUILD_NOSIGN=1 bash ozo-rpmbuild.sh`
  builds unsigned in a scratch tree. The script always passes
  `--define "_topdir <tree>"` (default `/srv/rpmbuild`, which is also what the
  build hosts' `~/.rpmmacros` sets, from `ozo-rpmbuild/.rpmmacros`), creates
  `SOURCES` and `SPECS` if missing, finds its files next to itself, and names
  the RPM it signs with `rpm -E %{?dist}`. Only the exact value `1` skips
  signing. With neither variable set (the build hosts) it lints, builds the
  SRPM and RPM, and signs, as before. **Verified** 2026-12-06: stub unit tests
  (`tests/unit/*rpmbuild.bats`) on both lab VMs, and unsigned builds of all
  four on `ozo-lab-alma10` (EL10). Signing on the real build hosts: not run.
  Before 2026-12-06 this repo's script differed: `OZO_RPMBUILD_SIGN=0`
  (now `OZO_RPMBUILD_NOSIGN=1`), `_topdir` passed only when overridden, the
  RPM path built from `.el<rhel>` instead of `%{dist}`, and it had to be run
  from its own directory. Build the 1.0.2 RPM for upgrade tests with
  `tests/package/build-old-rpm.sh` (see "Getting OLD.rpm" above); don't
  rely on a leftover copy on a lab VM.
- **Showing a test fails on 1.0.2:** make a copy of 1.0.2 with only the two
  testability changes (config path `${MARIADB_DUMP_CONFIGURATION:-...}`, and
  the main block wrapped in `main` behind a `BASH_SOURCE` guard), then run
  with `OZO_TEST_SCRIPT=/path/to/copy` (both suites honour it). For the
  integration suite also set `OZO_IT_PASSWORD=Simple-Pass-1`, because 1.0.2
  can't log in with the default test password (unquoted `-p${PASS}`).
- Target platform: AlmaLinux, RHEL and Rocky Linux 9 and 10; Debian
  "PENDING". EL9's MariaDB 10.5 is untested (no lab VM).

## Architecture and key facts (1.1.0)

- Runs as root from `/etc/cron.d/ozo-mariadb-backup` daily at 04:00
  (unchanged). `main` sets `set -euo pipefail` and `umask 077`, makes a
  private `mktemp -d` work dir (option file, clients' stderr), and an `EXIT`
  trap removes it and any `.partial` file and logs an unexpected stop.
- Config: `MARIADB_DUMP_CONFIGURATION` from the environment, default
  `/etc/ozo-mariadb-backup.conf` (unchanged). Refused unless owned by the
  running user and not group/other-writable; warning if group/other-readable.
  Then `source`d.
- Authentication modes: `password` (default; USER/PASS written to
  `client.cnf` with `"..."` quoting, `\` → `\\`, `"` → `\"`), `socket`
  (`MARIADB_DUMP_AUTH="socket"`: `[client] user=root`), or
  `MARIADB_DUMP_OPTION_FILE` (operator file, refused unless owned by the
  running user with no group/other bits). Always passed as the first
  argument, `--defaults-file=` (not `--defaults-extra-file`: DeBrA verified
  `~/.my.cnf` overrides an extra file). `socket`/`host`/`port`/`protocol` are
  copied from `my_print_defaults client client-server client-mariadb`.
- Listing: `-N -B -r -e 'SELECT SCHEMA_NAME FROM information_schema.SCHEMATA
  ORDER BY SCHEMA_NAME'`, exit status checked, read line by line.
- Preflight (warn only, D3): the account's own rows in
  `information_schema.USER_PRIVILEGES` (filtered on `GRANTEE` built from
  `CURRENT_USER()`); warns about missing `SELECT`, `SHOW VIEW`, `TRIGGER`,
  `EVENT`, `RELOAD`. `--events` is added only if `EVENT` is present.
- Dump: `mariadb-dump --defaults-file=F --single-transaction --routines
  --triggers --default-character-set=utf8mb4 --no-tablespaces --flush-logs
  --ignore-table=mysql.event [--events] -- DB | bzip2 -c >
  STAMP-DB-mysqldump.sql.bz2.partial`, then trailer check
  (`bzip2 -dc | tail -n 1 | grep -q '^-- Dump completed'`), then `mv` to
  the final name (unchanged: `YYYYmmdd-HHMMSS-<db>-mysqldump.sql.bz2`).
- Retention after a successful dump only: `find DIR/ -maxdepth 1 -type f`
  with `-name` = 14-digit timestamp pattern + glob-escaped DB name +
  `-mysqldump.sql.bz2` (or `.sql.bz2.partial`, or `.sql`), `-mtime +KEEP_DAYS
  -delete`.
- Exit codes: 0 success, 1 any failure (including a database name with `/`
  or a control character, and an invalid `MARIADB_DUMP_KEEP_DAYS`, which
  still dumps but deletes nothing).
- RPM: config `%attr(0600,root,root) %config(noreplace)`; `%post` chmods an
  existing config to 0600; script 0755; `%license LICENSE`; `%doc README.md
  CHANGELOG.md`; the tarball made by `ozo-rpmbuild.sh` now holds those three
  files too.

## Pitfalls and fixes

- **`--events` without the `EVENT` privilege fails the whole dump**
  (`Couldn't execute 'show events': Access denied ... (1044)`, exit 2). So
  `--events` must stay conditional, or every 1.0.x install on the old grant
  breaks. **Verified** 10.11.19.
- **`USER_PRIVILEGES` shows every account's rows** to an account with global
  `SELECT`; filter on `GRANTEE`. **Verified** 10.11.19.
- **Privileges through roles** don't appear in `USER_PRIVILEGES`: an account
  with `EVENT` only via a default role gets a warning and no `--events`.
  **Inferred**.
- **`--` ends `mariadb-dump`'s options**; a database named like an option is
  taken as a name. **Verified** 10.11.19 (`Unknown database
  '--result-file=/tmp/x'`, no file written).
- **The log tag has spaces**, so journald stores no `SYSLOG_IDENTIFIER`:
  `journalctl -t "OZO MariaDB Backup"` finds nothing. Use
  `journalctl SYSLOG_FACILITY=16` (and the tag is at the start of
  `MESSAGE`). Unchanged since 1.0.0 to keep existing filters. **Verified**
  Alma 10.
- **rpm keeps a kept config's old mode.** Upgrading 1.0.2 (non-`%config`,
  0644) → 1.1.0 (`%config(noreplace)`, 0600) with an edited file keeps the
  content and the 0644 mode (new default to `.rpmnew`, 0600), so the `%post`
  `chmod` is what makes it 0600. An unedited file is replaced with the new
  one at 0600. **Verified** (`rpm -U --noscripts`, and the lifecycle test).
- Bash `${p//\\/\\\\}` doesn't double a backslash on 5.2; use a `bs="\\"`
  variable (DeBrA, **Verified**). ShellCheck flags `bs='\'` (SC1003); `"\\"`
  is the same string without the warning.
- A `[0-9]*-foo-mysqldump...` glob also matches `x-foo`'s files: the tests'
  own helper fell into the S3 trap until it switched to a regex.
- The unit stubs need every external tool on the private PATH (`basename`,
  `cp`, `cut` were missing at first and broke the call log silently).

## Developed expertise

- `--single-transaction` gives a consistent dump only for InnoDB tables;
  1.1.0 warns about others by name. **Documented** (DeBrA).
- `--flush-logs` once per database rotates the binary log once per database
  and runs `FLUSH LOCAL TABLES` (DeBrA, **Verified**); kept by D3.
- The dumps are local to the database server, so they're only a backup once
  another tool copies them off-host (for example OZO Rdiff Backup pulling
  `/var`). **Inferred**; README note for Commela.
- **MariaDB 11.8.9** (Debian 13): `SELECT, SHOW VIEW, TRIGGER, EVENT,
  RELOAD` on `*.*` dumps routines, triggers, events and views, and the
  restore matches the fingerprint. The 11.3+ `SHOW CREATE ROUTINE` privilege
  isn't needed when the account has global `SELECT`. **Verified** 2026-12-06
  (integration test 4 on Debian).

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
  both EL9 and EL10 (so `OSRELE` must be **determined at runtime**; the human,
  2026-12-06). Done in 1.1.0: `OSRELE="$(rpm -E '%{rhel}')"`, checked numeric. Keep the human's steps working; if a change
  would alter them, raise it with the human first.
