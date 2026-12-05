# OZO MariaDB Backup: onboarding plan (variant 1)

Author: Linny (Senior Server Engineer), 2026-12-04. Amended by the consultant
on 2026-12-04, at the human's request, to add DeBrA to the M2 review (section
2.5). Status: draft, awaiting the human's approval.

Scope: get the team from "never seen it" to "understood, reviewed, documented
and tested". This plan does not fix bugs; fixes follow in their own plan once
the human has read the review. The credential findings are serious enough that
an interim, hand-applied mitigation is suggested to the human straight away
(STATUS.md next step 2).

## 1. Read and understand (M1)

Done in a first pass on 2026-12-04; results in `../KNOWLEDGE.md`.

1. Read `README.md`, `ozo-mariadb-backup.sh`, the spec, cron file, config,
   `ozo-rpmbuild.sh`, `CHANGELOG.md`, `LICENSE`. Done.
2. Compare the spec with `ozo-rpmbuild/SPECS/ozo-mariadb-backup.spec`. Done:
   identical.
3. Still to do: read MariaDB's `mariadb-dump`, option-file and `unix_socket`
   documentation to settle privileges, character set and authentication.
4. Ask the human the open questions in `../STATUS.md`.

## 2. Initial code review (M2), by Linny and DeBrA

Linny leads on the script, packaging and host; DeBrA reviews everything that
touches the database (section 2.5).

### 2.1 Method

On a Linux machine chosen with the human (section 4.3), never on a production
database server.

- `shellcheck -s bash ozo-mariadb-backup.sh` and `shellcheck -s bash ozo-rpmbuild.sh`.
- `rpmlint ozo-mariadb-backup.spec`; build in throwaway AlmaLinux 9 and 10 and
  `rpmlint` the binary RPM.
- Read for: credential handling; file modes; error handling and exit codes;
  restore path; scheduling (cron vs a systemd timer, overlap); logging;
  retention; dump consistency and character set; FHS and packaging policy.

### 2.2 Output

A review in `agents-documentation/`, each finding with file and line, what's
wrong, why, and the fix, grouped **must fix**, **should fix**, **consider**.

### 2.3 Preliminary findings from reading (to confirm in M2)

**Must fix**

- Config with the database password installed 0644 (world-readable).
- Password passed on the command line (`-p${PASS}`), visible in `ps`.
- Config not `%config(noreplace)`: upgrades overwrite the password.
- Dumps and dump directory probably world-readable (no `umask 077`).
- Failed dumps don't fail the run; partial dump files left behind.
- No documented or tested restore path.
- No automated tests (section 4).

**Should fix**

- `utf8` (utf8mb3) instead of `utf8mb4`.
- Substring match when skipping databases.
- Tool output discarded; failure logged at `info`.
- `MARIADB_DUMP_KEEP_DAYS` unvalidated and described as a count in the README.
- Spec: `Requires` lacks `mariadb` (client), `bzip2`, `findutils`,
  `util-linux`, `cronie`, `which`; `%changelog` missing 1.0.2; no `%license`;
  SPDX licence tag (Lawra); hard-coded paths instead of macros.
- `ozo-rpmbuild.sh`: no shebang; `OSRELE` hard-coded; `[[ -f "$SPECPATH/" ]]`.
- Service name hard-coded to `mariadb`.

**Consider**

- Unix-socket authentication as root, which needs no stored password at all.
- Stream straight to the compressor (`mysqldump ... | zstd` or `bzip2`) with
  `set -o pipefail`, and write to a temporary name then rename, so a partial
  dump never looks complete.
- `mariadb-backup` (physical, hot) for large servers, with dumps kept for
  portability.
- A systemd service and timer instead of cron.
- Say in the README that dumps must be copied off-host to count as a backup.

### 2.4 Security, for PaulBlart

Ask PaulBlart to review credential storage and exposure (config mode, argv,
option file vs `unix_socket`), dump file permissions, the least-privilege
`GRANT`, and that the config is `source`d as root. His findings feed the fix
plan's priority order.

### 2.5 Database review, for DeBrA

DeBrA (database systems administrator) joined the team on 2026-12-04. This
project is a database backup tool, and several of the preliminary findings
are in her field rather than Linny's, so she should take part in the M2
review alongside Linny and PaulBlart. Linny owns the host and the package;
she owns what the script does to and with the database. Ask her to review:

- **Credentials, from the database side:** the stored password in a
  world-readable config and on the command line; whether an option file
  readable only by root, or `unix_socket` authentication as root, should
  replace it; and the least-privilege `GRANT` for the backup account (the
  minimum `mariadb-dump` needs, including for routines, triggers, events and
  views). PaulBlart covers the threat; she covers what MariaDB supports.
- **Failure handling:** a failed dump is reported as success and partial
  files are left behind. She should confirm how `mariadb-dump` reports
  errors and what a correct success check looks like (exit codes through the
  compression pipe, and the "Dump completed" trailer).
- **Dump correctness:** consistency (`--single-transaction` for InnoDB, and
  what happens to non-transactional tables), character set (`utf8` versus
  `utf8mb4`), and whether routines, triggers, events and views are included.
- **Restore testing:** today there is none. She should design the restore
  test in section 4.3 (what to load, how to compare: `CHECKSUM TABLE`, row
  counts, routine definitions) and the documented restore procedure in
  section 3.
- **Method:** when logical dumps are right, and when `mariadb-backup`
  (physical, hot) suits larger servers better.

Her findings go into the same review, grouped **must fix**, **should fix**
and **consider**.

## 3. Comments and documentation pass with Commela (M3)

After M2.

- Commela reviews comments against the OZO house style.
- README: correct `MARIADB_DUMP_KEEP_DAYS`; add a **Restore** section
  (`bunzip2 -c <file> | mariadb <db>`, into a scratch database first); a
  **Security** note on file modes and the password; a note that dumps must
  leave the host; the test command from M4; credits from
  `agents-documentation/README.md`.
- Lawra checks the licence tag and credits wording.

## 4. Automated test suite (M4): CRITICAL, missing today

### 4.1 Unit tests (any Linux dev machine; no database)

- **Bats** (`bats-core`, `bats-support`, `bats-assert`) and **`shellcheck`**.
- Stubs on a prepended `PATH`: `mysql`, `mysqldump`, `bzip2`, `systemctl`,
  `logger`, `which`, `date`. Each records arguments; `mysql` returns a canned
  database list; `mysqldump` can be told to fail.
- Backwards-compatible testability changes, made in the fix plan: allow
  `MARIADB_DUMP_CONFIGURATION` to be overridden by environment for tests
  (default unchanged), and wrap the main block in a `main` function so Bats
  can `source` the functions.
- First tests (each fails on today's code): a failed `mysqldump` gives exit 1;
  no password appears in any recorded command line; dump files are created
  0600; a database named `info` is not skipped; retention deletes only that
  database's files older than the limit.

### 4.2 Package tests

Build and run install, upgrade (from the 1.0.2 RPM) and remove in throwaway
AlmaLinux 9 and 10; `rpmlint` both; check that an edited
`/etc/ozo-mariadb-backup.conf` survives an upgrade and has mode 0600.

### 4.3 Integration and restore tests (separate, run only when asked)

A throwaway AlmaLinux 9 and 10 container or VM with `mariadb-server`: create
test databases (InnoDB, a routine, a trigger, a view, and a row with a 4-byte
UTF-8 character), run the script, then **restore** each dump into a fresh
instance and compare with `CHECKSUM TABLE` and the routine definitions.

Where to run (the human chooses): a container (Podman or Docker, not
installed today) fits this one well, since no kernel module is needed; a
throwaway Hyper-V VM; or WSL Debian 13 for unit tests only.

### 4.4 Contesta

Once the suite is meant to be complete, Contesta runs and audits it.

## Teammates

- **DeBrA**: section 2.5, database-side review, and the restore test design.
- **PaulBlart**: section 2.4, credentials and file modes.
- **Commela**: section 3.
- **Lawra**: licence tag and credits.
- **Contesta**: section 4.4, once the suite is complete.
